<#
  Farol FD - instala/atualiza o agente de monitoramento. Chamado pelo Atualizar-Wallpaper.ps1
  rodando como SYSTEM (tarefa FirstDecision-TelaBloqueio, boot + a cada hora), em processo
  separado: qualquer erro aqui fica só no log do Farol e não afeta wallpaper/tela de bloqueio.

  Lê o bloco "farol" da cópia local do manifest (o launcher a mantém atualizada):
    "farol": { "run": true, "anel": ["NOTE-1100", "*"], "servidor": "https://...:8443/v1/ingest",
               "agente": {"repoPath": "farol/farol-agente.exe", "sha256": "..."},
               "ca":     {"repoPath": "farol/ca.crt",          "sha256": "..."} }

  - Anel de teste (opcional): "teste": { "anel": ["NOTE-1100"], "agente": {"repoPath": "...", "sha256": "..."} }
    As máquinas dele recebem a versão nova antes; as outras do anel seguem em "agente". Sem o bloco, ou com
    ele malformado, vale "agente" para todas (tirar o bloco devolve as de teste à versão geral).
  - Fora do anel ou run=false: não faz nada (não desinstala).
  - Com C:\ProgramData\FirstDecision\Farol\nao-instalar.txt (removido pela central): não reinstala.
  - Já instalado com o mesmo executável, CA e endereço: sai sem mexer em nada.
  - Arquivos baixados do GitHub numa pasta só de SYSTEM/Administradores e conferidos pelo SHA-256.
  - Falhou: espera 6 h antes de tentar de novo (não insiste a cada hora).
  Código de saída: 0 ok/nada a fazer, 1 erro.
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Base        = 'C:\ProgramData\FirstDecision\Farol'
$Pacote      = Join-Path $Base 'pacote'
$LogFile     = Join-Path $Base 'Farol.log'
$EstadoFile  = Join-Path $Base 'ultima-falha.txt'
$Manifest    = 'C:\ProgramData\FirstDecision\PopupScripts\manifest.json'
$Destino     = 'C:\Program Files\FarolFD'
$RawBase     = 'https://raw.githubusercontent.com/firstdecisionltda/popups-fd/main'
$EsperaFalha = New-TimeSpan -Hours 6

function Log([string]$m, [string]$n = 'INFO') {
    try {
        if (-not (Test-Path $Base)) { New-Item -ItemType Directory $Base -Force | Out-Null; Restringir $Base }
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Move-Item $LogFile "$LogFile.old" -Force }
        Add-Content -Path $LogFile -Value ("[{0}] [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $n, $m) -Encoding UTF8
    } catch { }
}
function Restringir([string]$p) {
    # Só SYSTEM e Administradores (usuário comum não troca o que o SYSTEM vai executar).
    & icacls.exe $p /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q | Out-Null
    if ($LASTEXITCODE) { throw "icacls falhou em $p" }
}
function Hash([string]$p) { if (Test-Path -LiteralPath $p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash } else { '' } }
function Agente([string[]]$argumentos) {
    # No PowerShell 5.1, com 'Stop', a primeira linha que o agente escreve em stderr vira exceção e
    # interrompe o script antes de testar $LASTEXITCODE (máquina sem TPM nunca chegava ao -sem-tpm).
    $ErrorActionPreference = 'Continue'
    & $exe @argumentos 2>&1 | ForEach-Object { Log "agente: $_" }
}
function SalvarTexto([string]$p, [string]$t) { [IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding $false)) }

if (-not [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) { Write-Host 'Farol: só roda como SYSTEM.'; exit 0 }

try {
    if (-not (Test-Path $Manifest)) { exit 0 }
    $raw = [IO.File]::ReadAllText($Manifest).TrimStart([char]0xFEFF)
    $f = ($raw | ConvertFrom-Json).farol
    if (-not $f -or $f.run -ne $true) { exit 0 }
    $anel = @($f.anel)
    if (-not ($anel -contains '*' -or $anel -contains $env:COMPUTERNAME)) { exit 0 }
    # Removido pela central (ação "Remover Farol"): não reinstala enquanto a marca existir.
    if (Test-Path (Join-Path $Base 'nao-instalar.txt')) { exit 0 }
    foreach ($c in 'servidor', 'agente', 'ca') { if (-not $f.$c) { throw "manifest sem farol.$c" } }
    if ($f.servidor -notmatch '^https://[^/]+/v1/ingest$') { throw "servidor inválido no manifest: $($f.servidor)" }
    foreach ($c in 'agente', 'ca') {
        if ($f.$c.repoPath -notmatch '^farol/[A-Za-z0-9._-]+$' -or $f.$c.sha256 -notmatch '^[0-9A-Fa-f]{64}$') { throw "farol.$c inválido no manifest" }
    }

    New-Item -ItemType Directory $Base -Force | Out-Null
    Restringir $Base

    # Anel de teste: só troca qual agente esta máquina recebe.
    $agente = $f.agente
    if ($f.teste -and @($f.teste.anel) -contains $env:COMPUTERNAME) {
        $t = $f.teste.agente
        if ($t -and "$($t.repoPath)" -match '^farol/[A-Za-z0-9._-]+$' -and "$($t.sha256)" -match '^[0-9A-Fa-f]{64}$') { $agente = $t }
        else { Log 'farol.teste inválido no manifest; uso o agente geral' 'AVISO' }
    }

    # Já está tudo certo? (caminho de toda hora: só leitura, sem rede)
    $svc = Get-Service FarolAgente -ErrorAction SilentlyContinue
    $cfgOk = $false
    if (Test-Path "$Destino\config.json") {
        try { $cfgOk = ((Get-Content "$Destino\config.json" -Raw | ConvertFrom-Json).servidor -eq $f.servidor) } catch { }
    }
    $exeOk = (Hash "$Destino\farol-agente.exe") -eq $agente.sha256
    $caOk  = (Hash "$Destino\certs\ca.crt") -eq $f.ca.sha256
    if ($svc -and $exeOk -and $caOk -and $cfgOk) {
        if ($svc.Status -ne 'Running') { Start-Service FarolAgente; Log 'serviço estava parado; iniciado.' }
        Remove-Item $EstadoFile -ErrorAction SilentlyContinue
        exit 0
    }

    if (Test-Path $EstadoFile) {
        $quando = [datetime](Get-Content $EstadoFile -Raw).Trim()
        if ((Get-Date) - $quando -lt $EsperaFalha) { exit 0 }
    }

    Log "início: serviço=$([bool]$svc) exe=$exeOk ca=$caOk endereço=$cfgOk"

    # Baixa e confere o pacote (pasta só de SYSTEM/Administradores).
    New-Item -ItemType Directory $Pacote -Force | Out-Null
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient
    $arquivos = @{ 'farol-agente.exe' = $agente; 'ca.crt' = $f.ca }
    foreach ($nome in $arquivos.Keys) {
        $item = $arquivos[$nome]
        $alvo = Join-Path $Pacote $nome
        if ((Hash $alvo) -eq $item.sha256) { continue }
        $tmp = "$alvo.baixando"
        $wc.DownloadFile("$RawBase/$($item.repoPath)?cb=$(Get-Date -Format yyyyMMddHHmmss)", $tmp)
        if ((Hash $tmp) -ne $item.sha256) { Remove-Item $tmp -Force; throw "hash não confere: $nome (GitHub ainda com cópia antiga ou arquivo adulterado)" }
        Move-Item $tmp $alvo -Force
    }
    $exeNovo = Join-Path $Pacote 'farol-agente.exe'
    $exe = Join-Path $Destino 'farol-agente.exe'

    if ($svc -and (Test-Path "$Destino\config.json") -and (Test-Path "$Destino\certs")) {
        # Atualização: troca executável/CA/endereço; mantém chave e certificado da máquina.
        Stop-Service FarolAgente -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 60 -and (Get-Process farol-agente -ErrorAction SilentlyContinue); $i++) { Start-Sleep 1 }
        # agente preso (ex.: 0.5.2 esperando a saída de um script): não larga o exe; encerra à força
        if (Get-Process farol-agente -ErrorAction SilentlyContinue) {
            Log 'agente não parou em 60 s; encerrando à força' 'AVISO'
            Get-Process farol-agente -ErrorAction SilentlyContinue | Stop-Process -Force
            Start-Sleep 3
        }
        if (-not $exeOk) { Copy-Item $exeNovo $exe -Force }
        if (-not $caOk) { Copy-Item (Join-Path $Pacote 'ca.crt') "$Destino\certs\ca.crt" -Force }
        if (-not $cfgOk) {
            $cfg = Get-Content "$Destino\config.json" -Raw | ConvertFrom-Json
            $cfg.servidor = $f.servidor
            SalvarTexto "$Destino\config.json" ($cfg | ConvertTo-Json)
        }
        Restringir $Destino
        Start-Service FarolAgente
        Log "atualizado: versão $(& $exe versao)"
    } else {
        # Instalação nova: chave no TPM (ou do Windows se não houver TPM 2.0) e pedido de inscrição.
        if ($svc) { & sc.exe delete FarolAgente | Out-Null; Start-Sleep 2 }
        New-Item -ItemType Directory "$Destino\certs" -Force | Out-Null
        Restringir $Destino
        Copy-Item $exeNovo $exe -Force
        Copy-Item (Join-Path $Pacote 'ca.crt') "$Destino\certs\ca.crt" -Force
        SalvarTexto "$Destino\config.json" (@{ servidor = $f.servidor; cert_cliente = 'certs\maquina.crt'; chave_cliente = 'tpm'; ca = 'certs\ca.crt' } | ConvertTo-Json)
        Agente 'gerar-chave', '-forcar'
        if ($LASTEXITCODE) {
            Log 'sem TPM 2.0 utilizável; chave protegida pelo Windows (fora do TPM).' 'WARN'
            Agente 'gerar-chave', '-forcar', '-sem-tpm'
            if ($LASTEXITCODE) { throw 'não foi possível criar a chave da máquina' }
        }
        Agente 'instalar'
        if ($LASTEXITCODE) { throw 'falha ao instalar o serviço' }
        Restringir $Destino
        Start-Service FarolAgente
        Log "instalado: versão $(& $exe versao); inscrição pedida, aguardando aprovação da TI"
    }
    Remove-Item $EstadoFile -ErrorAction SilentlyContinue
    exit 0
} catch {
    Log "ERRO: $($_.Exception.Message)" 'ERROR'
    try { SalvarTexto $EstadoFile (Get-Date -Format o) } catch { }
    exit 1
}
