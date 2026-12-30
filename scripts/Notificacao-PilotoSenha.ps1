<#
.SYNOPSIS
    Popup do piloto da nova troca de senha (SSPR). Aparece só para os participantes do piloto.

.DESCRIPTION
    - Quem recebe: o popup pergunta a um fluxo do Power Automate ($UrlConsulta), que confere o grupo
      'Popup - Troca de Senha' no Entra e a data da última troca. Sem internet, usa a última resposta guardada.
    - Fase A (antes de $DataInicio): aviso + conferir cadastro do método de verificação.
    - Fase B (a partir de $DataInicio até $DataFim): lembrete diário para trocar a senha, com atalhos
      para aka.ms/sspr, Sophos Connect e o passo a passo. Para de aparecer quando a troca é confirmada.
    - Persistente: sem X e sem Alt+F4. Só sai quando a troca é confirmada ou a pessoa sai do grupo
      (confere sozinho a cada $MinutosConferir min). Ao abrir um link, o aviso encolhe para não cobrir a página.
    - Botão "Já troquei": consulta o fluxo na hora. Se a troca aparece, encerra; se não, volta para o aviso.
    - Visual novo da First Decision (base comum).
    - Teste: $env:FD_POPUP_HOJE = 'aaaa-mm-dd' simula a data; $env:FD_PILOTO_FORCAR = '1' ignora a lista
      e a marca de "Já troquei".

.NOTAS
    Este arquivo é UTF-8 com BOM. Se reeditar, mantenha essa codificação.
#>

param([switch]$Teste, [string]$Foto)   # mostram o popup sem consultar o fluxo, sem gravar no registro e sem abrir links

# ====================== CONFIGURACAO ======================
$DataInicio     = [datetime]'2026-12-07'   # quem trocou a partir daqui não vê mais; igual à data do fluxo
$DataFim        = [datetime]'2027-01-04'   # último dia em que o popup aparece (dia do bloqueio de verdade)
$DataPrazo      = [datetime]'2026-12-30'   # data AVISADA no popup (contagem regressiva); o bloqueio real é em 04/01/2027 e não aparece
$DataBloqueio   = [datetime]'2026-12-30'   # dia do bloqueio anunciado no popup (igual para todos)
$DataInsistir   = [datetime]'2026-12-23'   # ondas 2 e 3: a cada 20 min até a véspera; a partir daqui, a cada 10 min
# Restantes da onda 1 (hash do usuário, o repositório é público): bloqueio em 18/12 e aviso a cada 10 min
$BloqueioOnda1  = [datetime]'2026-12-18'
$Onda1          = @('E5D8B3E6D775CE773A5826BB272E811572AEA0867AAE5C999B9BC131DE79BF9E',
                    'F3B2D4D84B13851AA0D83781998E8D9FA7169BB752CC4398C9442CCB586146B1',
                    '2CA727E11BBA3D646B16EF41BF0194E8F7B5FBD1862A8A76F5122BC347717282')
$LinkConteudo   = 'https://firstdecisioncombr.sharepoint.com/:f:/s/Suporte2/IgDgUJMs0W7sS439WfUab8C_AfC_Tn1N6qXdvY5eQ5LLSWA'
$ChaveRegistro  = 'HKCU:\Software\FirstDecision\Popups'
$ValorRegistro  = 'PilotoSenhaConcluido'
$UrlConsulta    = 'https://442dd1b66b0fe707956c439769cd9d.e9.environment.api.powerplatform.com:443/powerautomate/automations/direct/cu/29/workflows/f8ee6a19b3344488a78fa3952e45d6ad/triggers/manual/paths/invoke?api-version=1&sp=%2Ftriggers%2Fmanual%2Frun&sv=1.0&sig=m4LD6Fpk27aWpD6WsI7ybLLUdTwIPIuzIlt2wHJane4'
$ValorMostrar   = 'PilotoSenhaMostrar'   # última resposta do fluxo (1 = mostrar), usada quando não há internet
$ValorForaOnda  = 'PilotoSenhaForaDaOnda3' # dia (aaaammdd) em que o fluxo disse que a pessoa não é da onda: só pergunta de novo no dia seguinte

# ====================== QUEM E QUANDO ======================
$forcar = $Teste -or $Foto -or $env:FD_PILOTO_FORCAR -eq '1'
$hoje = (Get-Date).Date
$hashUsuario = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes("$env:USERNAME".ToLower()))).Replace('-', '')
$ehOnda1 = $Onda1 -contains $hashUsuario
if ($env:FD_POPUP_HOJE) { try { $hoje = ([datetime]$env:FD_POPUP_HOJE).Date } catch {} }
$ehBps = "$env:USERDNSDOMAIN $((whoami /upn 2>$null))" -match 'firstbps'
if ($ehBps) { $DataInsistir = [datetime]'2026-12-28' }
if ($hoje -gt $DataFim) { return }

function Set-Marca([string]$nome, [int]$valor) {
    if ($Teste -or $Foto) { return }
    try { if (-not (Test-Path $ChaveRegistro)) { New-Item -Path $ChaveRegistro -Force | Out-Null }; Set-ItemProperty -Path $ChaveRegistro -Name $nome -Value $valor -Type DWord } catch {}
}
function Get-Marca([string]$nome) {
    try { return (Get-ItemProperty -Path $ChaveRegistro -Name $nome -ErrorAction Stop).$nome } catch { return $null }
}

# Pergunta ao fluxo na internet (grupo no Entra + data da última troca de senha). $null = sem resposta.
function Get-RespostaFluxo {
    try {
        $corpo = @{ usuario = $env:USERNAME.ToLower() } | ConvertTo-Json -Compress
        $r = Invoke-RestMethod -Uri $UrlConsulta -Method Post -Body $corpo -ContentType 'application/json' -TimeoutSec 15 -UseBasicParsing
        if ($r -and $null -ne $r.mostrar) { return $r }
    } catch {}
    return $null
}
function Test-JaTrocou($r) {
    try { return [bool]($r.trocouEm -and ([datetime]$r.trocouEm).ToLocalTime() -ge $DataInicio) } catch { return $false }
}

if (-not $forcar) {
    if ((Get-Marca $ValorRegistro) -eq 1) { return }

    # A tarefa dispara a cada 10 min; fora da onda 1 só valem as dos minutos 00, 20 e 40, até $DataInsistir.
    if (-not $ehOnda1 -and $hoje -lt $DataInsistir -and ((Get-Date).Minute % 20) -ge 10) { return }
    if ((Get-Marca $ValorForaOnda) -eq [int]$hoje.ToString('yyyyMMdd')) { return }

    # ---- 1) Pergunta ao fluxo ----
    $resposta = Get-RespostaFluxo

    if ($resposta) {
        if ($resposta.mostrar -eq $true) {
            Set-Marca $ValorMostrar 1
        } else {
            Set-Marca $ValorMostrar 0
            if ($resposta.noGrupo -ne $true) { Set-Marca $ValorForaOnda ([int]$hoje.ToString('yyyyMMdd')) }
            elseif (Test-JaTrocou $resposta) { Set-Marca $ValorRegistro 1 }
            return
        }
    } else {
        # ---- 2) Sem internet ou fluxo fora: usa a última resposta guardada ----
        if ((Get-Marca $ValorMostrar) -ne 1) { return }

        # ---- 3) E, se o AD estiver ao alcance (rede/VPN), confere a data da troca ----
        if ($hoje -ge $DataInicio) {
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript({
                param($u)
                $u = $u -replace '[\\\*\(\)\x00]', ''
                $s = New-Object System.DirectoryServices.DirectorySearcher
                $s.Filter = "(&(objectCategory=person)(objectClass=user)(sAMAccountName=$u))"
                [void]$s.PropertiesToLoad.Add('pwdlastset')
                $s.ClientTimeout = New-TimeSpan -Seconds 6
                $r = $s.FindOne()
                if ($r -and $r.Properties['pwdlastset'].Count -gt 0) { [datetime]::FromFileTime([int64]$r.Properties['pwdlastset'][0]) }
            }).AddArgument($env:USERNAME)
            $ultimaTroca = $null
            try {
                $h = $ps.BeginInvoke()
                if ($h.AsyncWaitHandle.WaitOne(8000)) { $res = @($ps.EndInvoke($h)); if ($res.Count -gt 0 -and $res[0] -is [datetime]) { $ultimaTroca = $res[0] } }
            } catch {}
            if ($ultimaTroca -and $ultimaTroca -ge $DataInicio) { Set-Marca $ValorRegistro 1; Set-Marca $ValorMostrar 0; return }
        }
    }
}

# ====================== UMA JANELA POR VEZ ======================
# Se o popup da hora anterior ainda estiver aberto nesta sessão, não abre outro por cima.
$mutexOk = $false
$mutex = $null
try {
    $mutex = New-Object System.Threading.Mutex($false, 'Local\FD_Popup_PilotoSenha')
    try { $mutexOk = $mutex.WaitOne(0) } catch { $mutexOk = $true }   # mutex abandonado = instância anterior morreu
} catch { $mutexOk = $true }   # se a trava falhar, mostra o popup normalmente
if (-not $mutexOk) { return }

$faseB = $hoje -ge $DataInicio
$dataTxt = $DataInicio.ToString('dd/MM')

# ====================== TEXTOS ======================
if (-not $faseB) {
    $Titulo   = "Você faz parte do piloto da nova troca de senha!"
    $Mensagem = "A partir de segunda, $dataTxt, você vai poder trocar ou recuperar sua senha sozinho, a qualquer hora, sem abrir chamado.`n`nAntes disso, confira se o seu celular está cadastrado. Leva menos de 1 minuto."
    $Aviso    = ""
    $Botoes   = @(
        @{ Texto = "Conferir meu cadastro"; Primario = $true;  Acao = 'cadastro' },
        @{ Texto = "Ver o passo a passo";   Primario = $false; Acao = 'conteudo' },
        @{ Texto = "Lembrar depois";        Primario = $false; Acao = 'fechar' }
    )
} else {
    # Idade da senha: calculada com a data da última troca que o fluxo devolve.
    if ($forcar -and -not $resposta) { $resposta = Get-RespostaFluxo }
    $idade = ''
    try {
        $troca = ([datetime]$resposta.trocouEm).ToLocalTime()
        $meses = ($hoje.Year - $troca.Year) * 12 + $hoje.Month - $troca.Month
        if ($hoje.Day -lt $troca.Day) { $meses-- }
        $a = [math]::Floor($meses / 12); $m = $meses % 12
        $pa = $(if ($a -eq 1) { '1 ano' } elseif ($a -gt 1) { "$a anos" })
        $pm = $(if ($m -eq 1) { '1 mês' } elseif ($m -gt 1) { "$m meses" })
        if ($resposta.trocouEm -and $meses -ge 3) { $idade = "Você usa a mesma senha há $((@($pa, $pm) | Where-Object { $_ }) -join ' e '). " }
    } catch {}
    $dias = ($DataBloqueio - $hoje).Days
    $quando = $DataBloqueio.ToString('dd/MM')
    if ($dias -gt 1)      { $Titulo = "Faltam $dias dias para trocar a sua senha"; $Aviso = "Em $quando, quem não trocou será bloqueado: computador, e-mail, Teams e VPN." }
    elseif ($dias -eq 1)  { $Titulo = "Falta 1 dia: seu acesso será bloqueado amanhã";         $Aviso = "Troque a senha hoje. Quem não trocar será bloqueado amanhã, ${quando}: computador, e-mail, Teams e VPN." }
    elseif ($dias -eq 0)  { $Titulo = "Último dia: seu acesso será bloqueado hoje";           $Aviso = "Troque a senha agora. Quem não trocar será bloqueado hoje, ${quando}: computador, e-mail, Teams e VPN." }
    else                  { $Titulo = "O prazo acabou: troque a sua senha agora"; $Aviso = "O prazo terminou em $quando. Sem a troca, seu acesso pode ser bloqueado a qualquer momento." }
    $Mensagem = "${idade}Se ela vazar, outra pessoa entra no seu e-mail e nos seus arquivos como se fosse você.`n`nA troca leva poucos minutos. Use 8 caracteres ou mais, com maiúscula, minúscula, número e símbolo. Nome, empresa e sequências são recusados.`n`nFora do escritório? Depois da troca, conecte a VPN com a senha nova e aperte Windows$([char]0xA0)+$([char]0xA0)L."
    if (-not $idade) { $Mensagem = $Mensagem.Replace('Se ela vazar', 'Se a sua senha vazar') }
    if ($ehBps) { $Aviso += "`nE-mail @firstbps: troque também a senha em webmail-seguro.com.br." }
    $Botoes   = @(
        @{ Texto = "Trocar minha senha agora"; Primario = $true;  Acao = 'sspr' },
        @{ Texto = "Conectar a VPN";           Primario = $false; Acao = 'vpn' },
        @{ Texto = "Passo a passo";            Primario = $false; Acao = 'conteudo' },
        @{ Texto = "Já troquei";               Primario = $false; Acao = 'concluido' }
    )
}

$Passos = @()
if ($ehBps -and $faseB) {
    if ($dias -gt 1) { $Titulo = "Faltam $dias dias para trocar as suas duas senhas" }
    $Mensagem = "${idade}Se ela vazar, outra pessoa entra no seu e-mail e nos seus arquivos como se fosse você."
    if ($dias -gt 1) { $Aviso = "Em $quando, quem não trocou a senha do computador será bloqueado: computador, Teams e VPN." }
    $Passos = @(
        @{ Numero = '1'; Titulo = 'Senha do computador'; Sub = 'Windows, Teams e VPN'; Botao = 'Trocar senha do computador'; Acao = 'sspr'
           Itens = @('Clique no botão abaixo (aka.ms/sspr).', 'Confirme pelo celular e crie a senha nova.', 'Fora do escritório: conecte a VPN com a senha nova e aperte Windows + L.')
           Link = 'Sem celular cadastrado? Cadastre antes'; LinkAcao = 'cadastro' },
        @{ Numero = '2'; Titulo = 'Senha do e-mail'; Sub = '@firstbps (Locaweb)'; Botao = 'Abrir o webmail'; Acao = 'webmail'
           Itens = @('Entre no webmail-seguro.com.br com a senha atual.', 'Clique no seu e-mail, no canto superior direito.', 'Escolha Alterar senha, informe a atual e a nova.', 'Atualize a senha no celular e no Outlook.')
           Link = 'Esqueceu a senha? Abra um chamado'; LinkAcao = '' }
    )
    $Aviso += "`nSenha nova: 8 caracteres ou mais, com maiúscula, minúscula, número e símbolo."
    $Botoes = @(
        @{ Texto = "Conectar a VPN"; Primario = $false; Acao = 'vpn' },
        @{ Texto = "Passo a passo";  Primario = $false; Acao = 'conteudo' },
        @{ Texto = "Já troquei";     Primario = $true;  Acao = 'concluido' }
    )
}
# Sem método de verificação cadastrado: a troca pelo aka.ms/sspr não funciona. Avisa antes (o fluxo informa semMetodo).
if ($faseB -and $resposta -and $resposta.semMetodo -eq $true) {
    $Passos = @()
    $Titulo = "Antes de trocar a senha, cadastre o seu celular"
    $Mensagem = "${idade}Sem o celular cadastrado, a troca da senha do computador não funciona. O cadastro leva 2 minutos:`n`n1. Clique no botão abaixo e entre com o seu e-mail e a senha atual.`n2. Escolha Adicionar método e depois Microsoft Authenticator (ou Telefone).`n3. Volte aqui e troque a senha."
    if ($ehBps) { $Mensagem += "`n`nE-mail @firstbps: depois, troque também a senha em webmail-seguro.com.br." }
    $Aviso = $(if ($dias -ge 0) { "Em $quando, quem não trocou a senha do computador será bloqueado: computador, Teams e VPN." } else { "O prazo terminou em $quando. Sem a troca, seu acesso pode ser bloqueado a qualquer momento." })
    $Botoes = @(
        @{ Texto = "Cadastrar meu celular";   Primario = $true;  Acao = 'cadastro' },
        @{ Texto = "Trocar minha senha";       Primario = $false; Acao = 'sspr' },
        @{ Texto = "Já troquei";               Primario = $false; Acao = 'concluido' }
    )
}

function Abrir([string]$alvo) { if ($Teste) { "abriria: $alvo" | Out-Host } else { Start-Process $alvo } }
$BotaoFechar = @{ Texto = "Fechar"; Primario = $true; Acao = { $script:PodeFechar = $true; $janela.Close() } }
$BotaoVoltar = @{ Texto = "Voltar"; Primario = $true; Acao = { Show-Principal } }

function Show-Principal {
    if ($script:LargJanela) { $janela.Width = $script:LargJanela }
    $script:Larg = $script:LargInicial
    Set-TelaPopupFD $janela $Titulo $Mensagem $Aviso $BotoesTela
}
# Depois de abrir um link, encolhe o aviso para a pessoa conseguir usar a página
function Show-Compacto {
    if (-not $script:LargJanela) { $script:LargJanela = $janela.Width }
    $janela.Width = [math]::Min(500, $script:LargJanela)
    $script:Larg = 412
    Set-TelaPopupFD $janela "Troque a sua senha" "Depois de trocar, clique em Já troquei. Este aviso só sai depois da troca." '' @(
        @{ Texto = "Voltar";     Primario = $false; Acao = { Show-Principal } },
        @{ Texto = "Já troquei"; Primario = $true;  Acao = { Invoke-Acao 'concluido' } })
}

function Invoke-Acao([string]$acao) {
    switch ($acao) {
        'cadastro' { Abrir 'https://aka.ms/mysecurityinfo'; Show-Compacto }
        'sspr'     { Abrir 'https://aka.ms/sspr'; Show-Compacto }
        'webmail'  { Abrir 'https://webmail-seguro.com.br'; Show-Compacto }
        'conteudo' { if ($LinkConteudo -like 'http*') { Abrir $LinkConteudo; Show-Compacto } }
        'vpn'      {
            $gui = @("${env:ProgramFiles(x86)}\Sophos\Connect\GUI\scgui.exe", "$env:ProgramFiles\Sophos\Connect\GUI\scgui.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($gui) { Abrir $gui; Show-Compacto }
            else {
                Set-TelaPopupFD $janela "VPN" "Não encontrei o Sophos Connect neste computador. Abra-o pelo menu Iniciar." '' @(
                    $BotaoVoltar)
            }
        }
        'concluido' {
            # Não confia só no clique: confere a troca e só então para de mostrar.
            Set-TelaPopupFD $janela "Conferindo a sua troca..." "Só um instante."
            $janela.Cursor = 'Wait'; $janela.Dispatcher.Invoke([action]{}, 'ApplicationIdle')
            $r = Get-RespostaFluxo
            $janela.Cursor = $null
            if ($r -and (Test-JaTrocou $r)) {
                Set-Marca $ValorRegistro 1; Set-Marca $ValorMostrar 0
                Set-TelaPopupFD $janela "Troca confirmada. Obrigado!" "Este lembrete não vai mais aparecer." '' @($BotaoFechar)
            } elseif ($r) {
                Set-TelaPopupFD $janela "Ainda não encontramos a troca da sua senha." "Se você acabou de trocar, espere alguns minutos e clique em Já troquei de novo. Este aviso só sai depois da troca." '' @($BotaoVoltar)
            } else {
                Set-TelaPopupFD $janela "Não foi possível conferir agora." "Verifique a sua internet e tente de novo. Este aviso só sai depois da troca." '' @($BotaoVoltar)
            }
        }
        'fechar'   { $janela.Close() }
    }
}
$BotoesTela = @(foreach ($b in $Botoes) { $acao = $b.Acao; @{ Texto = $b.Texto; Primario = $b.Primario; Acao = [scriptblock]::Create("Invoke-Acao '$acao'") } })
$Popup = @{ Titulo = $Titulo; Texto = $Mensagem; Aviso = $Aviso; Botoes = $BotoesTela }

$script:Cartoes = $Passos; $script:TituloInicial = $Titulo; $script:Larg = $(if ($Passos.Count) { 600 } else { 412 })
$script:LargInicial = $script:Larg; $script:LargJanela = $null
# ====================== BASE VISUAL FIRST DECISION ======================
# Bloco igual em todos os popups, inserido pelo montar.py. Não editar aqui:
# mude novo-visual\base\PopupBase.ps1 e monte de novo.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$LogoBase64 = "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"

# Ajusta as quebras: título em uma linha quando possível; nos demais textos, estreita
# o bloco enquanto a altura não muda, para não sobrar uma palavra sozinha na última linha
function Set-QuebraFD($bloco, [double]$largura, [switch]$Titulo) {
    $altura = { param($l) $bloco.Measure((New-Object Windows.Size $l, 5000)); $bloco.DesiredSize.Height - $bloco.Margin.Top }
    $bloco.ClearValue([Windows.FrameworkElement]::MaxWidthProperty)
    if ($Titulo) {
        $bloco.FontSize = 18
        while ($bloco.FontSize -gt 16 -and (& $altura $largura) -gt $bloco.FontSize * 1.8) { $bloco.FontSize -= 0.5 }
        if ((& $altura $largura) -gt $bloco.FontSize * 1.8) { $bloco.FontSize = 18 }
    }
    $h = & $altura $largura; $l = $largura
    while ($l -gt 200 -and (& $altura ($l - 6)) -le $h + 0.5) { $l -= 6 }
    $bloco.MaxWidth = $l
}

# Preenche (ou troca) textos e botões da janela aberta
function Set-TelaPopupFD($janela, [string]$Titulo, [string]$Texto, [string]$Aviso, [object[]]$Botoes = @()) {
    # hífen que não quebra linha (senão "bem-estar" vira "bem-" / "estar")
    $h = [string][char]0x2011
    $p = $janela.FindName('passos'); if ($p) { $p.Visibility = $(if ($script:Cartoes -and $Titulo -eq $script:TituloInicial) { 'Visible' } else { 'Collapsed' }) }
    $janela.FindName('titulo').Text = $Titulo.Replace('-', $h)
    $janela.FindName('texto').Text = $Texto.Replace('-', $h)
    $janela.FindName('texto').Visibility = $(if ($Texto) { 'Visible' } else { 'Collapsed' })
    $janela.FindName('aviso').Text = $Aviso
    $janela.FindName('caixaAviso').Visibility = $(if ($Aviso) { 'Visible' } else { 'Collapsed' })
    Set-QuebraFD $janela.FindName('titulo') $script:Larg -Titulo
    if ($Texto) { Set-QuebraFD $janela.FindName('texto') $script:Larg }
    if ($Aviso) { Set-QuebraFD $janela.FindName('aviso') ($script:Larg - 28) }
    $linhas = $janela.FindName('botoes'); $linhas.Children.Clear()
    # até 2 botões: uma linha; 3 ou mais: principal em cima e os outros embaixo
    if ($script:Cartoes) { $grupos = @(, $Botoes) }
    elseif ($Botoes.Count -gt 2) { $grupos = @(, @($Botoes | Where-Object { $_.Primario })) + @(, @($Botoes | Where-Object { -not $_.Primario })) }
    elseif ($Botoes.Count) { $grupos = @(, $Botoes) } else { $grupos = @() }
    foreach ($grupo in $grupos) {
        $linha = New-Object Windows.Controls.Primitives.UniformGrid
        $linha.Rows = 1
        $linha.Margin = $(if ($linhas.Children.Count) { '-5,10,-5,0' } else { '-5,20,-5,0' })
        if ($Botoes.Count -eq 1) { $linha.Width = 270 }
        foreach ($def in $grupo) {
            $b = New-Object Windows.Controls.Button
            $b.Style = $janela.Resources['B']
            $b.Content = $def.Texto
            $b.Margin = '5,0,5,0'
            $b.Tag = $def.Acao
            if ($grupo.Count -gt 2) { $b.FontSize = 13 }
            if ($def.Primario) { $b.Background = 'White'; $b.BorderThickness = 0; $b.Foreground = '#011C53' }
            else { $b.Background = 'Transparent'; $b.BorderBrush = '#6F83B5'; $b.BorderThickness = 1.2; $b.Foreground = 'White' }
            $b.Add_Click({ $script:FechouPor = "botão: $($this.Content)"; & $this.Tag })
            [void]$linha.Children.Add($b)
        }
        [void]$linhas.Children.Add($linha)
    }
}

function Show-PopupFD {
    param(
        [string]$Titulo,
        [string]$Texto,
        [string]$Aviso,                     # caixa amarela de destaque (opcional)
        [object[]]$Botoes = @(),            # @{ Texto = ''; Primario = $true; Acao = { } }; a ação fecha com $janela.Close()
        [int]$TempoAutoFecha = 0,           # segundos; 0 = não fecha sozinho
        [switch]$Festa,                     # confetes e fogos (aniversário)
        [string]$Foto                       # caminho do PNG: só gera a imagem e sai
    )
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
 WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize"
 Width="500" SizeToContent="Height" FontFamily="Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
 <Window.Resources>
  <Style x:Key="B" TargetType="Button">
   <Setter Property="Height" Value="40"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
     <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="20">
      <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
     <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger></ControlTemplate.Triggers>
   </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="X" TargetType="Button">
   <Setter Property="Foreground" Value="#BEC8DC"/><Setter Property="FontSize" Value="14"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
     <Border Background="Transparent" Padding="8,4,0,4"><ContentPresenter/></Border></ControlTemplate></Setter.Value></Setter>
   <Style.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers>
  </Style>
 </Window.Resources>
 <Grid>
 <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
 <Canvas x:Name="fogos" Height="0"/>
 <Grid x:Name="cartao" Grid.Row="1" Margin="18">
  <Border CornerRadius="18" Background="#011C53"><Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="3" Opacity="0.4"/></Border.Effect></Border>
  <Border CornerRadius="18"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#012468" Offset="0"/><GradientStop Color="#011C53" Offset="0.6"/><GradientStop Color="#01153F" Offset="1"/></LinearGradientBrush></Border.Background>
  <Grid><Canvas x:Name="confetes"/>
  <StackPanel Margin="26,20,26,24">
   <Grid>
    <Image x:Name="logo" Height="34" HorizontalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
    <Button x:Name="fechar" Style="{StaticResource X}" Content="&#x2715;" HorizontalAlignment="Right" VerticalAlignment="Top" ToolTip="Fechar" AutomationProperties.Name="Fechar"/>
   </Grid>
   <TextBlock x:Name="titulo" FontSize="18" FontWeight="Bold" Foreground="White" TextWrapping="Wrap" TextAlignment="Center" Margin="0,20,0,0"/>
   <TextBlock x:Name="texto" FontSize="14" Foreground="#DEE5F5" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" LineHeight="21"/>
   <Grid x:Name="passos" Visibility="Collapsed" Margin="0,16,0,0"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions></Grid>
   <Border x:Name="caixaAviso" Background="#FFB703" CornerRadius="10" Padding="14,9" Margin="0,16,0,0" Visibility="Collapsed">
    <TextBlock x:Name="aviso" FontSize="13" FontWeight="SemiBold" Foreground="#011C53" TextWrapping="Wrap" TextAlignment="Center"/></Border>
   <StackPanel x:Name="botoes"/>
  </StackPanel></Grid></Border>
 </Grid>
 </Grid>
</Window>
'@
    $janela = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x))
    $janela.Title = "First Decision - $Titulo"
    $script:FechouPor = 'outro'

    $bi = New-Object Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.StreamSource = New-Object IO.MemoryStream(,[Convert]::FromBase64String($LogoBase64)); $bi.CacheOption = 'OnLoad'; $bi.EndInit()
    $janela.FindName('logo').Source = $bi
    $janela.FindName('fechar').Add_Click({ $script:FechouPor = 'X'; $janela.Close() })

    if ($script:Cartoes) {
        $janela.Width = 700
        $coluna = 0
        foreach ($c in $script:Cartoes) {
            $borda = New-Object Windows.Controls.Border
            $borda.CornerRadius = 12; $borda.Background = '#1AFFFFFF'; $borda.BorderBrush = '#40FFFFFF'; $borda.BorderThickness = 1; $borda.Padding = '16,14,16,14'
            $dock = New-Object Windows.Controls.DockPanel
            $pe = New-Object Windows.Controls.StackPanel; [Windows.Controls.DockPanel]::SetDock($pe, 'Bottom')
            $b = New-Object Windows.Controls.Button; $b.Style = $janela.Resources['B']; $b.Content = $c.Botao; $b.Background = 'White'; $b.BorderThickness = 0; $b.Foreground = '#011C53'; $b.Margin = '0,12,0,0'
            $b.Tag = [scriptblock]::Create("Invoke-Acao '$($c.Acao)'"); $b.Add_Click({ & $this.Tag }); [void]$pe.Children.Add($b)
            $l = New-Object Windows.Controls.TextBlock; $l.Text = $c.Link; $l.FontSize = 12; $l.Foreground = '#FFB703'; $l.HorizontalAlignment = 'Center'; $l.Margin = '0,8,0,0'
            if ($c.LinkAcao) { $l.Cursor = 'Hand'; $l.TextDecorations = 'Underline'; $l.Tag = [scriptblock]::Create("Invoke-Acao '$($c.LinkAcao)'"); $l.Add_MouseLeftButtonUp({ & $this.Tag }) }
            [void]$pe.Children.Add($l); [void]$dock.Children.Add($pe)
            $corpo = New-Object Windows.Controls.StackPanel; [Windows.Controls.DockPanel]::SetDock($corpo, 'Top')
            foreach ($def in @(@("$($c.Numero). $($c.Titulo)", 16, 'Bold', 'White', '0'), @($c.Sub, 12, 'Normal', '#9FB0D8', '0,0,0,6'))) {
                $x1 = New-Object Windows.Controls.TextBlock; $x1.Text = $def[0]; $x1.FontSize = $def[1]; $x1.FontWeight = $def[2]; $x1.Foreground = $def[3]; $x1.Margin = $def[4]; [void]$corpo.Children.Add($x1)
            }
            foreach ($item in $c.Itens) {
                $x2 = New-Object Windows.Controls.TextBlock; $x2.Text = "$([char]0x2022) $item"; $x2.FontSize = 13; $x2.Foreground = '#DEE5F5'; $x2.TextWrapping = 'Wrap'; $x2.Margin = '0,5,0,0'; [void]$corpo.Children.Add($x2)
            }
            [void]$dock.Children.Add($corpo); $borda.Child = $dock
            [Windows.Controls.Grid]::SetColumn($borda, $coluna); $coluna += 2
            [void]$janela.FindName('passos').Children.Add($borda)
        }
    }
    Set-TelaPopupFD $janela $Titulo $Texto $Aviso $Botoes
    if ($Festa) { $janela.FindName('fogos').Height = 150; if ($Foto) { Add-FestaFD $janela } }

    if ($Foto) {
        $janela.Left = -5000; $janela.Top = 0   # fora da tela: não aparece para ninguém
        $janela.Show(); $janela.UpdateLayout(); $janela.Dispatcher.Invoke([action]{}, 'ApplicationIdle')
        if ($Festa) { $fim = (Get-Date).AddSeconds(3); while ((Get-Date) -lt $fim) { $janela.Dispatcher.Invoke([action]{}, 'Background'); Start-Sleep -Milliseconds 20 } }
        $r = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]($janela.ActualWidth * 2)), ([int]($janela.ActualHeight * 2)), 192, 192, ([Windows.Media.PixelFormats]::Pbgra32)
        $r.Render($janela)
        $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($r))
        $f = [IO.File]::Create($Foto); $e.Save($f); $f.Close(); $janela.Close()
        return
    }

    # Entrada: a janela inteira sobe de baixo até o canto inferior direito. A animação do
    # WPF ficava em ~30 quadros por segundo e engasgava; aqui a posição é calculada pelo
    # relógio e atualizada direto durante menos de 1 s. Fogos e confetes vêm depois.
    $script:chegou = $false
    $area = [Windows.SystemParameters]::WorkArea.Height
    if ($env:FD_ALTURA_TESTE) { $area = [double]$env:FD_ALTURA_TESTE }
    $janela.Content.Measure((New-Object Windows.Size $janela.Width, 5000))
    $altura = $janela.Content.DesiredSize.Height
    if ($altura -gt $area) { $f = $area / $altura; $janela.Content.LayoutTransform = New-Object Windows.Media.ScaleTransform $f, $f; $janela.Width = $janela.Width * $f }
    $posicionar = {
        $a = [Windows.SystemParameters]::WorkArea
        $janela.Left = $a.Right - $janela.ActualWidth
        $janela.Top = $(if ($script:chegou) { $a.Bottom - $janela.ActualHeight } else { $a.Bottom + 60 })
    }
    $janela.Add_SizeChanged({ & $posicionar })
    $janela.Add_Loaded({ & $posicionar })
    $janela.Add_ContentRendered({
        $partida = New-Object Windows.Threading.DispatcherTimer
        $partida.Interval = [TimeSpan]::FromMilliseconds(200)   # espera o popup estar todo desenhado
        $partida.Add_Tick({
            $this.Stop()
            $a = [Windows.SystemParameters]::WorkArea
            $de = $a.Bottom + 10; $ate = $a.Bottom - $janela.ActualHeight; $dura = 900.0; $aquece = 150.0
            [GC]::Collect()
            $rel = [Diagnostics.Stopwatch]::StartNew(); $prox = 0.0
            while ($true) {
                $ms = $rel.Elapsed.TotalMilliseconds
                if ($ms -lt $prox) { [Threading.Thread]::SpinWait(200); continue }
                $prox = $ms + 4
                $p = ($ms - $aquece) / $dura
                if ($p -ge 1) { break }
                # antes de $aquece fica fora da tela, só preparando o laço
                if ($p -lt 0) { $janela.Top = $a.Bottom + 60 + ($ms % 2) } else { $r = 1 - $p; $janela.Top = $de + ($ate - $de) * (1 - $r * $r * $r) }
            }
            $script:chegou = $true; & $posicionar
            if ($Festa) { Add-FestaFD $janela }
        })
        $partida.Start()
    })

    # Conta pelo relógio (e não só pelo intervalo do timer): se o notebook suspender
    # com o popup aberto, ao acordar ele fecha na hora em vez de parecer novo.
    $relogio = New-Object Windows.Threading.DispatcherTimer
    if ($TempoAutoFecha -gt 0) {
        $inicio = Get-Date
        $relogio.Interval = [TimeSpan]::FromSeconds(1)
        $relogio.Add_Tick({ if (((Get-Date) - $inicio).TotalSeconds -ge $TempoAutoFecha) { $script:FechouPor = 'tempo'; $janela.Close() } })
        $relogio.Start()
    }
    $janela.Add_Closed({ $relogio.Stop(); $janela.Dispatcher.InvokeShutdown() })
    $janela.Show()
    [Windows.Threading.Dispatcher]::Run()
}
# ====================== FIM DA BASE VISUAL ======================

# ====================== PERSISTENCIA ======================
# Fica fora da base visual de propósito (o montar.py reescreve aquele bloco): a função
# de trocar a tela é embrulhada para esconder o X, barrar o fechamento e ligar a conferência.
$MinutosConferir = 5
$script:PodeFechar = $false
$script:Vigiando = $false
$TelaBase = ${function:Set-TelaPopupFD}

function Set-TelaPopupFD {
    & $TelaBase @args
    $w = $args[0]
    $w.FindName('fechar').Visibility = 'Collapsed'
    if ($script:Vigiando -or $Foto) { return }
    $script:Vigiando = $true
    $w.Add_Closing({ param($origem, $e) if (-not $script:PodeFechar) { $e.Cancel = $true } })
    $w.Add_StateChanged({ if ($this.WindowState -ne 'Normal') { $this.WindowState = 'Normal' } })

    # Confere sozinho (em segundo plano, para não travar a janela) se a pessoa já trocou ou saiu do grupo
    $script:Pedido = $null
    $script:Proxima = (Get-Date).AddMinutes($MinutosConferir)
    $vigia = New-Object Windows.Threading.DispatcherTimer
    $vigia.Interval = [TimeSpan]::FromSeconds(1)
    $vigia.Add_Tick({
        if ($script:PodeFechar) { $this.Stop(); return }
        if ($script:Pedido) {
            if (-not $script:Pedido.H.IsCompleted) { return }
            $r = $null
            try { $r = @($script:Pedido.PS.EndInvoke($script:Pedido.H))[0] } catch {}
            $script:Pedido.PS.Dispose(); $script:Pedido = $null
            if (-not $r -or $null -eq $r.mostrar -or $r.mostrar -eq $true) { return }
            $this.Stop(); Set-Marca $ValorMostrar 0
            if (Test-JaTrocou $r) {
                Set-Marca $ValorRegistro 1
                Show-Principal
                Set-TelaPopupFD $janela "Troca confirmada. Obrigado!" "Este lembrete não vai mais aparecer." '' @($BotaoFechar)
            } else { $script:PodeFechar = $true; $janela.Close() }
        } elseif ((Get-Date) -ge $script:Proxima) {
            $script:Proxima = (Get-Date).AddMinutes($MinutosConferir)
            if ((Get-Date).Date -gt $DataFim) { $script:PodeFechar = $true; $janela.Close(); return }
            $janela.Topmost = $true
            $ps = [PowerShell]::Create()
            [void]$ps.AddScript({
                param($url, $u)
                try { Invoke-RestMethod -Uri $url -Method Post -Body (@{ usuario = $u } | ConvertTo-Json -Compress) -ContentType 'application/json' -TimeoutSec 20 -UseBasicParsing } catch {}
            }).AddArgument($UrlConsulta).AddArgument($env:USERNAME.ToLower())
            $script:Pedido = @{ PS = $ps; H = $ps.BeginInvoke() }
        }
    })
    $vigia.Start()
}

if ($Foto) { Show-PopupFD @Popup -Foto (Join-Path (Resolve-Path $Foto).Path 'troca-senha.png'); return }
Show-PopupFD @Popup
if ($Teste) { "Fechado por: $FechouPor" }
if ($mutex) { try { $mutex.ReleaseMutex() } catch {}; $mutex.Dispose() }
