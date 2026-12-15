<#
.SYNOPSIS
    Popup do piloto da nova troca de senha (SSPR). Aparece só para os participantes do piloto.

.DESCRIPTION
    - Quem recebe: o popup pergunta a um fluxo do Power Automate ($UrlConsulta), que confere o grupo
      'Popup - Troca de Senha' no Entra e a data da última troca. Sem internet, usa a última resposta guardada.
    - Fase A (antes de $DataInicio): aviso + conferir cadastro do método de verificação.
    - Fase B (a partir de $DataInicio até $DataFim): lembrete diário para trocar a senha, com atalhos
      para aka.ms/sspr, Sophos Connect e o passo a passo. Para de aparecer quando a troca é confirmada.
    - Botão "Já troquei": consulta o fluxo na hora. Se a troca aparece, encerra; se não, avisa e o popup volta depois.
    - Visual igual aos demais popups (azul First Decision, logo, entrada deslizando).
    - Teste: $env:FD_POPUP_HOJE = 'aaaa-mm-dd' simula a data; $env:FD_PILOTO_FORCAR = '1' ignora a lista
      e a marca de "Já troquei".

.NOTAS
    Este arquivo é UTF-8 com BOM. Se reeditar, mantenha essa codificação.
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ====================== CONFIGURACAO ======================
$DataInicio     = [datetime]'2026-12-07'   # quem trocou a partir daqui não vê mais; igual à data do fluxo
$DataFim        = [datetime]'2026-12-22'   # último dia da onda 1 (15 a 22/12)
$LinkConteudo   = 'https://firstdecisioncombr.sharepoint.com/:f:/s/Suporte2/IgDgUJMs0W7sS439WfUab8C_AfC_Tn1N6qXdvY5eQ5LLSWA'
$ChaveRegistro  = 'HKCU:\Software\FirstDecision\Popups'
$ValorRegistro  = 'PilotoSenhaConcluido'
$UrlConsulta    = 'https://442dd1b66b0fe707956c439769cd9d.e9.environment.api.powerplatform.com:443/powerautomate/automations/direct/cu/29/workflows/f8ee6a19b3344488a78fa3952e45d6ad/triggers/manual/paths/invoke?api-version=1&sp=%2Ftriggers%2Fmanual%2Frun&sv=1.0&sig=m4LD6Fpk27aWpD6WsI7ybLLUdTwIPIuzIlt2wHJane4'
$ValorMostrar   = 'PilotoSenhaMostrar'   # última resposta do fluxo (1 = mostrar), usada quando não há internet

# ====================== QUEM E QUANDO ======================
$forcar = $env:FD_PILOTO_FORCAR -eq '1'
$hoje = (Get-Date).Date
if ($env:FD_POPUP_HOJE) { try { $hoje = ([datetime]$env:FD_POPUP_HOJE).Date } catch {} }
if ($hoje -gt $DataFim) { return }

function Set-Marca([string]$nome, [int]$valor) {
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

    # ---- 1) Pergunta ao fluxo ----
    $resposta = Get-RespostaFluxo

    if ($resposta) {
        if ($resposta.mostrar -eq $true) {
            Set-Marca $ValorMostrar 1
        } else {
            Set-Marca $ValorMostrar 0
            if (Test-JaTrocou $resposta) { Set-Marca $ValorRegistro 1 }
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
$ehBps = "$env:USERDNSDOMAIN $((whoami /upn 2>$null))" -match 'firstbps'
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
    $Titulo   = "Hoje é dia de trocar a sua senha"
    $Mensagem = "ATENÇÃO: a troca de senha é obrigatória. Caso não seja feita, o seu acesso será bloqueado.`n`nAcesse aka.ms/sspr e crie a senha nova. Ela precisa ter pelo menos 8 caracteres e misturar maiúscula, minúscula, número e símbolo."
    $Aviso    = "Fora do escritório? Logo depois da troca, conecte a VPN com a senha nova e bloqueie/desbloqueie o computador (Windows + L)."
    if ($ehBps) { $Aviso += "`nE-mail @firstbps: troque também a senha em webmail-seguro.com.br." }
    $Botoes   = @(
        @{ Texto = "Trocar minha senha agora"; Primario = $true;  Acao = 'sspr' },
        @{ Texto = "Conectar a VPN";           Primario = $false; Acao = 'vpn' },
        @{ Texto = "Passo a passo";            Primario = $false; Acao = 'conteudo' },
        @{ Texto = "Já troquei";               Primario = $false; Acao = 'concluido' }
    )
}

function Invoke-Acao([string]$acao) {
    switch ($acao) {
        'cadastro' { Start-Process 'https://aka.ms/mysecurityinfo' }
        'sspr'     { Start-Process 'https://aka.ms/sspr' }
        'conteudo' { if ($LinkConteudo -like 'http*') { Start-Process $LinkConteudo } }
        'vpn'      {
            $gui = @("${env:ProgramFiles(x86)}\Sophos\Connect\GUI\scgui.exe", "$env:ProgramFiles\Sophos\Connect\GUI\scgui.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            if ($gui) { Start-Process $gui } else { [System.Windows.Forms.MessageBox]::Show("Não encontrei o Sophos Connect neste computador. Abra-o pelo menu Iniciar.", "VPN") | Out-Null }
            return
        }
        'concluido' {
            # Não confia só no clique: confere a troca e só então para de mostrar.
            $lblTitulo.Text = "Conferindo a sua troca..."
            $form.UseWaitCursor = $true; $form.Refresh()
            $r = Get-RespostaFluxo
            $form.UseWaitCursor = $false
            if ($r -and (Test-JaTrocou $r)) {
                Set-Marca $ValorRegistro 1; Set-Marca $ValorMostrar 0
                $txt = "Troca confirmada. Obrigado!`n`nEste lembrete não vai mais aparecer."; $ico = 'Information'
            } elseif ($r) {
                $txt = "Ainda não encontramos a troca da sua senha.`n`nSe você acabou de trocar, pode levar alguns minutos para aparecer. Se ainda não trocou, acesse aka.ms/sspr.`n`nO lembrete volta mais tarde se a troca não for confirmada."; $ico = 'Warning'
            } else {
                $txt = "Não foi possível conferir agora. Verifique a sua internet.`n`nO lembrete volta mais tarde se a troca não for confirmada."; $ico = 'Warning'
            }
            [System.Windows.Forms.MessageBox]::Show($form, $txt, "Troca de senha", 'OK', $ico) | Out-Null
            $form.Close(); return
        }
        'fechar'   { $form.Close(); return }
    }
}

# ====================== CORES ======================
$CorFundo       = [System.Drawing.Color]::FromArgb(255, 1, 28, 83)
$CorDestaque    = [System.Drawing.Color]::FromArgb(255, 0, 155, 119)
$CorAlerta      = [System.Drawing.Color]::FromArgb(255, 255, 183, 3)
$CorTexto       = [System.Drawing.Color]::FromArgb(255, 222, 229, 245)
$CorBotaoFundo  = [System.Drawing.Color]::White
$CorBotaoTexto  = [System.Drawing.Color]::FromArgb(255, 1, 28, 83)
$CorBotaoHover  = [System.Drawing.Color]::FromArgb(255, 225, 230, 240)
$CorSecHover    = [System.Drawing.Color]::FromArgb(255, 22, 52, 118)
$CorX           = [System.Drawing.Color]::FromArgb(255, 190, 200, 220)
$RaioBotao      = 17

# ====================== LOGO (Base64) ======================
$LogoBase64 = "iVBORw0KGgoAAAANSUhEUgAAAJYAAAAoCAYAAAAcwQPnAAAQEUlEQVR4nN2ce5DlVXHHP33nzuwuD1EeA+wqKEiJsEpMKEiUEjAq+EKwlIfRVQLFQ4VENJqkQkFJEokxKZUlkZCUmJBATAJoQAojRjA8IhB05bUQXgvyWMLuwr7meb/5o7vnd+a3987sztw7u9BVv/rd+zuP7nNO//p09+n+wVYASX1bCW8j7qdKukvSWklDktZJOr+ot2Br0PdygqakTwHWYzwKHKuBfzGz0WCulpmpx7idAKnPzMYlfQ74alE0BswDFkS9vwCOk7QCOBN4ADAza/WQtmbxt9VLXHMGmnv4maT3Ffh7zdQTOCS9UtILklqSRoOeVlyflvT2Gq0/inaNXtP4coMmMErvJVYJBwHXSvoOcAqwQRI9llwNYBzYH3hF/G4Cy4DfBkaA54APRP0NuATbI/53nTZJZmaStAtwIdCHr8OtZnappMZLWnLF2zqXMK5KWvxD0NCcjs5ZjrEpqSHpPTHeocD/+Vq9QUnLomxU0sfieZ8kiz4aqnQ1i7KmalKtVtbMPoryvuhrn9r8XBXPB+p9vpSgpwvaARr4mzkCfEzSjWZ2maSmmY31COd4SIcRJkvn9flDLkFWSjoIOAx4wswei+fjWa2onxJlnBoo9LmpyrJPSeuCjn58blZHvyOzHfTWhK3BWOCL249P/FJJt5nZcvVO/G8vaQ9g7wI/wEJJ++Lz8IgkgFfjCvuApEEzWwkgaRGh4OMK9iOS5gO/CewJ3G9mt8QYxiW9CjgYeA3QAlYAd5vZ6uhvZ2DnaNsfNDSAnQuahszs8R7MR+9B0lhsT728xtrvihPP75DUX98uujC2vri/Q9KIpOE2+Iej7A2S9la1Vbckfa3o6z+j/pikByQdKOnnRV/XRz2T9PuSnmkz3qck/ZmkBZLODrwbanXG5Vv1iKT7ijHMpR48a2jgSmOjx1cnv1Ufbu4fDFwY20MvfFxNXCoMtME/EGWJN7dqq9HSV1w7At8B3lyU59Z1HvBlYPc2dOwJnIZLvqSp7jNr4O6PfmCnzRnctghN4B097L+BbwP7ApfiW18uXEnDGHCOpB+Z2XWqdJTZQupELwB3AzsA+1H51Z4EVgZNG+KuoLnBZGtQRdnCuIaAB3Em+D9J84BzqHSrp4Gv48x4WtyPNLNVkp4PmvqANxVzsgp4NJ6voAcW6csKJP1piPpRbQq5ZT4raY/YTrpmEamy4t4d+NIq/Eyt/IAajd8o+rgpno3ENnmrfPtM62+7on1u8VcW7fskDZb44veioGc82ny7W+PemtBU749Xcls5F5eOh+JvdIk3/UyDwGVmdnQshLrk37LQUepjbcTzfmB4c/uK+++GwZEnCBskrcK3xNzij5e0H/BfwE3AjwHMrBXMpTY0Ja1NMxvdolFuQ9BI07eH1xhu7o8DHwfWBe46w+RiHCXpi9Gua0zfiUHj+ZYwbxNYAzwYzNGCCTfCM8A3cbqbOBP+KnA28G+45Xl+MI51kaZtDubEARdvaNPMHgLOwie+nQ6Vz/9E0q+b2dgcSNSZwAZgJF0jwQitYJjPAp8D7sVflIRxXBk/DzhzCh1SMeaGXsIO0k0IV+Fdnu1V9htM0jSzy4Ar8De6PrmlNXa5pB2dpG3S1J4kUQrpIzP7SzNbDCwGPgpcGfVH8TF/dIp+54Wkn2DclyKUSqSBS5duXW3wjQfDnQk8TmU11mkawy3Jv45+tkWpNQkUZ3/h4b9C0mfNbLmZXQF8Arf2cnusuz2gskKPlHRYGDEHqsfHXb2CJlSTEr9f08X+V5rZhFIck94wsxckLcGV2RaVpCrpGgN+S9IP48inGy4I4RIjr3Z6TJYZk5m+PL5pR4dJGsBDck4ETpR0Ou5yeB2wK24gzAdugwnrcBWwFh+zcAPmJ/HsWeCNUbejTrZNQrF1maTLJW2UtD5M4JleG+J+eODoq+FMhv5SmNjtXBAtudm+TlJO7ox0DlXe6w/UcHw+ng/EfXGt/JKijzuK52sUwYAqXCOSfq3NOOqwTNLu0a4/2p3boe6Teol63vMtAdcDju9y/522sHE5c52PuyDexqYuiJzI7YG/Ao6cBR05xpXAzbhLYAB3RJbl66I8abm36OM2XGkHD7GZkGZhnJiZ3SXpLcBn8IPswehnI/AY8D1gqZm9GPVH5RL8Akmr8RCe1+LrMgzcybarY04Ncn/RlfGGpPNvttdY3I9MHG3w5lu+j6rgu3oIz3g8Wz7X8zJbiHndTdJCSTvVyqzT/2izSNIrZ4nf6njmFCR9Pxax3XY0U0gvckfGiue5JS6J+vXD6uznni6NdVJMVbuJzwWpL0y97RQ4Gu3GG+2bnRZbzohdMVJK+qaitZfQBN6Di/WtaX0cMU15V5TW6RyPsejlQpTb3WY5LdMarjNQtJ8q3qxlVUQpZva8Zqiwx9Y8CKw3s/Uz7Wc2kEcpnbg6J2Om11SL2Azf1lnAyWyqYyW0gO22dGBbAoWk+BAei7Us7kfXyjcb0vWQ1zT4G8FUZwPLgQcknZlW9BaMI42wrwIPAfdLOmZL++kKqLehye8KHHWrMC2dQ+VbcOpkdcjteWm7fro4B7kln1rDf2JZ3iPcqWvuXZuDUXlw4WZtZ8WcHlYbwwpJ8zXHOlenCcuwkpXAtfF7S0Rptn+i+O8/4vBVHmF5ZdCQvqwSMuHhTjykpp0ztdswFjiG8ZioXoVKt4N+qnk2fOwzYej5cR+NPucT55JzyVidJFYq0Tf1AF9Kh2tquErIMJrVkvaJ+t0Mo0lFOq958ezkwJ9hNR8paS7a9tXab45EadduIkkj6nylmIM/ro97OtzyrbBf0j9HHxslnRZl9V2jIz0d6G9E+YSR0WYe+8oGUzHWrdFgoNbB5l51szqZ6ovRfydLNJ9/sL6ws4X6BNfKTgm8bRlrmrZTLcqUW3iNORZJWriFdG+yzUl6rTyuvp17Yzp6plU51OFlyufTLZhCwZ51koP8SGZM7o3/Mr7NtBvAWNB1oZl9V13M3lGV6LAz8C48mnQYV9SvowrpqUOeo2aSxFvxHMUF+JHNT8zswWlwzo92i/Eoh1XA/5jZbYUl+RZCbZC0u5ndXetjF+DwoLs/cN9pZj8v8PXjoTpDeGLG7mZ2v6o8xuyrD/gNPM9zZ/wI6V48r3F9rnnR7nVUeZYtM/tvSbsB78MTUF4AbjezOyTZdBLrlhzY9MvWGVRZK4OSfhk4x6fAe6Om8fvMgIYU3ycEDXW4RdVWNBL3CYkV9PyhPCGiDsOSlsq3oQn/mKot7pOSHmzTLvEeHv0/Ujy/v9bHp+QRtnUYl/QDSQdGvUH5FphwXY6/mIMPaXIiSAmPSjqzWLc8drqkqPO0pOPVfh6XSmr0nLFiwnIruaHWf32CWvKF62p4cjGhxxT4hjuMvaTv+GjXL+lfO9RN2iXp8pyvAueFRb361p9ZQ6dG3QdUnUD8TBWDnjgFbslfhLdG3UG5bpr9XJ1jiPs5U9BT/r846uc56lJVnyZYq8kZT62gIefhlFkxlioFcKorCTu/w2CSsEy5mtJbPwOmSi/6DqresKRhraQfS7pZfvCetOT4T4o+zov/qXt9Te4qOUIuLcqyowrcx8WzkaLP+yX9UNLK+H96wYz3FXOyrOjnp6rS0lbLvzPxETmzr5T0K0XdXeWH5AnXFPPwtng2VszBw0HPPfF/XBXTfKLo9+La3EnSvfLdZV1RNi7p9rnaCo8uEE/lr/pC1O+msp7S8qTAkZN2p8LijPIDVEmM3AqPk0urNcWcfKMNjsdUSdwr4llDHhFR9vc7qiTZXqokYm53mzCWfBt+vJi3hxQva5RvH/eUSG0ZK8qujX5yDi6QZxYl452iiunGJS0vypOxhqKPfypwHiKPaEmJ9fyMFlDVJ4E+DCyhs9c8/TJvj//54YsSUlm/2sy+ot6l2h9B5U8TcJZ5NnM/gJndJw+j+fei3gY8NWsnKp/WAZK+RTW2pD/bZK7hq3HFWLiifaOZfT0WsM/MVgArNI1hFAbPSmAv3NB4PfC0pNuB24HrcQW+U+LFxJd28ESWDDRcZmbnRlkfbqj9nfxLQMfha7of8Ab8JKJR9GfARRGdMWBmP5X0C+CQGO+OM5UMyRyLqb7QsiXtEvKM8mHg5Hhzu5FPWEIu+EKqSV0DLA98Y3iQXgP4BRWjELQsonJagqfUTwVpOe2KM9Qovii3xwI2Mlwmfnd6iaTqjO8C4Lu40xbcintvXF+S9APgk2b2NJvOcf7fFf/STuZM3lWjpz9oupWKsRoxnmVFP8lga+Q6oKLdmqQbsNluORuDgHIx2kE9STUJEB4bdUJElfb1MM47M5VbuJtgAW4ipxQdwxNaM6Ejad7A5JOHx3FTvhXPyvPWfuCZqDfEZIbcLaR8s5AQYwXzbALpLTez78ndNGfjsWt7FNXGgHcDlwDHsOk8JwxF3f4O9PSZ2ZDchQCVZNrYob8Mw85D70mFs7W6Mn1+uqvdYEej7KwIkGt2IfS4HSTuB6kYeR5wRiQtjBaJC5+O+knHPKAesnONme2Pb5FvMrM34lv9QWa2H1WkxuNUWdYt4FhJi8xsOPC2JM2b7oA4yvvM7GYz+zAe5nwI8AU84DAZ+wh58skwk+c7V/wZPNgww7OPlLS4oGdI7t87Mer04b6t9M9t0Qu/NWJ1MltlAPiWmf1ND/WqxAdwDVUGUAv4I0mXSjpW7tf5RzzJQ1TSd3szexaPKm3iTHmGpI8TyQ+SDsajS28IxhmX1G9m6/Gz0Ea0GwRuknSWpPdLugi4U9LCdES2Jb5yaF4UivirzOwOM/tzPBKi3A3a9SFwXQ34dtQfxSNz/0PS78lDts/AY+33CnobwFUx/nIeNw80A6tQlaX1B1Fvc4MES6foFfJT965+YabDGNPqyjO0EbV30CaN6R44Qa5sv1mVSZ3tHpab2+X8rZP0elXnartEvcTZDu6JNhb95Rdt7lblJC5j4tdGm6fjf1p4N8UYByWtKvq5KtdM/pWbjN3vtGZJ51Py6Ne0Ypeq+jrPmKT943lahtersiiH2+k+dHg2FWxu/QYe8XCSmZ1kZkPMzQduJWeuU/Gjm/zIWRm8J+DvcWmWX59pRDzVMuAofFvIl2wf4ACqsa/HP/n4ZPZrZs8D7wRuodJtElfCgcAHYw5eQfFFm3i2I5PzEHeINqlnDQD/i0tbgp4di34yls3MbCOu8F/PZJ24pKcfjyh5p5k9RWXtz6f6Ok9+oaiE7agywAcyzapdyEpuGVNBCxer0ynvGRZzA54F/EvN4VeTCyVzLfB+udhfgqdW9QH34Wlb1+Kuhcz/ewLc+2z+UbVDgdNxq2lfXAd7Dv8uw8VmdleBVvJt7FG54n0ycBJuSW8PvAjcBXzT/As7Fvgz/e6xoH21pENwxjkWdzcswJXxx4Dv4wkaz0W7jcDV+EIbkWqGJ7BY1Huv3Pm7BHeJ7IQbKffhn2f6WzMbVmU1E7TuSWWovJjjjPvN+FlrC9D/A4fiWHg/upGoAAAAAElFTkSuQmCC"
$logoImage  = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream(,[Convert]::FromBase64String($LogoBase64))))

function Get-RoundedRectPath([System.Drawing.Rectangle]$Rect, [int]$Radius) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $Radius * 2
    $path.AddArc($Rect.X, $Rect.Y, $d, $d, 180, 90)
    $path.AddArc($Rect.Right - $d, $Rect.Y, $d, $d, 270, 90)
    $path.AddArc($Rect.Right - $d, $Rect.Bottom - $d, $d, $d, 0, 90)
    $path.AddArc($Rect.X, $Rect.Bottom - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

# ====================== FORM ======================
$L = 420
$form = New-Object System.Windows.Forms.Form
$form.FormBorderStyle = 'None'
$form.StartPosition   = 'Manual'
$form.TopMost         = $true
$form.ShowInTaskbar   = $false
$form.BackColor       = $CorFundo
$form.Font            = New-Object System.Drawing.Font("Segoe UI", 9)

$picLogo = New-Object System.Windows.Forms.PictureBox
$picLogo.Image = $logoImage; $picLogo.SizeMode = 'Zoom'
$picLogo.Size = New-Object System.Drawing.Size($logoImage.Width, $logoImage.Height)
$picLogo.Location = New-Object System.Drawing.Point([int](($L - $logoImage.Width) / 2), 16)

$btnFechar = New-Object System.Windows.Forms.Label
$btnFechar.Text = [char]0x2715; $btnFechar.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$btnFechar.ForeColor = $CorX; $btnFechar.AutoSize = $true
$btnFechar.Location = New-Object System.Drawing.Point(($L - 30), 14)
$btnFechar.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnFechar.Add_Click({ $form.Close() })
$btnFechar.Add_MouseEnter({ $btnFechar.ForeColor = [System.Drawing.Color]::White })
$btnFechar.Add_MouseLeave({ $btnFechar.ForeColor = $CorX })

# selo da fase
$lblSelo = New-Object System.Windows.Forms.Label
$lblSelo.Text = $(if ($faseB) { "TROCA DE SENHA" } else { "PILOTO · A PARTIR DE $dataTxt" })
$lblSelo.Font = New-Object System.Drawing.Font("Segoe UI", 7.5, [System.Drawing.FontStyle]::Bold)
$lblSelo.ForeColor = [System.Drawing.Color]::White; $lblSelo.BackColor = $CorDestaque
$lblSelo.AutoSize = $true; $lblSelo.Padding = New-Object System.Windows.Forms.Padding(8, 3, 8, 3)
$form.Controls.Add($lblSelo)
$lblSelo.Location = New-Object System.Drawing.Point([int](($L - $lblSelo.PreferredWidth) / 2), 62)

$lblTitulo = New-Object System.Windows.Forms.Label
$lblTitulo.Text = $Titulo
$lblTitulo.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$lblTitulo.ForeColor = [System.Drawing.Color]::White
$lblTitulo.TextAlign = 'MiddleCenter'
$lblTitulo.Location = New-Object System.Drawing.Point(20, 90)
$lblTitulo.Size = New-Object System.Drawing.Size(($L - 40), 48)

$lblMensagem = New-Object System.Windows.Forms.Label
$lblMensagem.Text = $Mensagem
$lblMensagem.ForeColor = $CorTexto
$lblMensagem.TextAlign = 'TopCenter'
$lblMensagem.Location = New-Object System.Drawing.Point(28, 140)
$tam = [System.Windows.Forms.TextRenderer]::MeasureText($Mensagem, $form.Font, (New-Object System.Drawing.Size(($L - 56), 1000)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
$lblMensagem.Size = New-Object System.Drawing.Size(($L - 56), ($tam.Height + 22))
$y = $lblMensagem.Bottom + 10

$controles = @($picLogo, $btnFechar, $lblTitulo, $lblMensagem)

if ($Aviso) {
    $pnlAviso = New-Object System.Windows.Forms.Label
    $pnlAviso.Text = $Aviso
    $pnlAviso.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $pnlAviso.ForeColor = $CorFundo; $pnlAviso.BackColor = $CorAlerta
    $pnlAviso.Padding = New-Object System.Windows.Forms.Padding(10, 7, 10, 7)
    $tamA = [System.Windows.Forms.TextRenderer]::MeasureText($Aviso, $pnlAviso.Font, (New-Object System.Drawing.Size(($L - 76), 1000)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
    $pnlAviso.Size = New-Object System.Drawing.Size(($L - 56), ($tamA.Height + 16))
    $pnlAviso.Location = New-Object System.Drawing.Point(28, $y)
    $controles += $pnlAviso
    $y = $pnlAviso.Bottom + 14
}

# ====================== BOTOES ======================
function New-Botao($def, [int]$x, [int]$yy, [int]$w) {
    $b = New-Object System.Windows.Forms.Label
    $b.Text = $def.Texto
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $b.Size = New-Object System.Drawing.Size($w, 36)
    $b.Location = New-Object System.Drawing.Point($x, $yy)
    $b.BackColor = $CorFundo
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.Tag = @{ Primario = $def.Primario; Hover = $false; Acao = $def.Acao }
    $b.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear($CorFundo)
        $rect = New-Object System.Drawing.Rectangle(0, 0, ($s.Width - 1), ($s.Height - 1))
        $path = Get-RoundedRectPath $rect $RaioBotao
        if ($s.Tag.Primario) {
            $br = New-Object System.Drawing.SolidBrush($(if ($s.Tag.Hover) { $CorBotaoHover } else { $CorBotaoFundo }))
            $g.FillPath($br, $path); $br.Dispose(); $corTx = $CorBotaoTexto
        } else {
            if ($s.Tag.Hover) { $br = New-Object System.Drawing.SolidBrush($CorSecHover); $g.FillPath($br, $path); $br.Dispose() }
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(150, 255, 255, 255), 1.2)
            $g.DrawPath($pen, $path); $pen.Dispose(); $corTx = [System.Drawing.Color]::White
        }
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = [System.Drawing.StringAlignment]::Center; $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
        $tb = New-Object System.Drawing.SolidBrush($corTx)
        $g.DrawString($s.Text, $s.Font, $tb, (New-Object System.Drawing.RectangleF(0, 0, $s.Width, $s.Height)), $sf)
        $tb.Dispose()
    })
    $b.Add_MouseEnter({ $this.Tag.Hover = $true; $this.Invalidate() })
    $b.Add_MouseLeave({ $this.Tag.Hover = $false; $this.Invalidate() })
    $b.Add_Click({ Invoke-Acao $this.Tag.Acao })
    return $b
}

$larg = $L - 56
$prim = $Botoes | Where-Object { $_.Primario }
$sec  = @($Botoes | Where-Object { -not $_.Primario })
$controles += New-Botao $prim 28 $y $larg
$y += 44
$wSec = [int](($larg - 8 * ($sec.Count - 1)) / $sec.Count)
for ($i = 0; $i -lt $sec.Count; $i++) {
    $controles += New-Botao $sec[$i] (28 + $i * ($wSec + 8)) $y $wSec
}
$y += 36 + 20

$form.Size = New-Object System.Drawing.Size($L, $y)
$form.Controls.AddRange($controles)
$picLogo.BackColor = [System.Drawing.Color]::Transparent

# faixa verde no topo
$form.Add_Paint({
    param($s, $e)
    $br = New-Object System.Drawing.SolidBrush($CorDestaque)
    $e.Graphics.FillRectangle($br, 0, 0, $form.Width, 4); $br.Dispose()
})

# ====================== POSICAO E ANIMACAO ======================
$screen  = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$xFinal  = $screen.Right  - $form.Width  - 16
$yFinal  = $screen.Bottom - $form.Height - 16
# entrada suave: surge já no lugar, sobe 18 px enquanto ganha opacidade (tempo real, não por passos)
$Deslize   = 18
$DuracaoMs = 420
$form.Opacity  = 0
$form.Location = New-Object System.Drawing.Point($xFinal, ($yFinal + $Deslize))
# desenho com buffer duplo para não piscar durante o fade
$prop = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic,Instance')
foreach ($c in @($form) + @($form.Controls)) { $prop.SetValue($c, $true, $null) }
$relogio   = New-Object System.Diagnostics.Stopwatch
$animTimer = New-Object System.Windows.Forms.Timer
$animTimer.Interval = 10
$animTimer.Add_Tick({
    $p  = [math]::Min(1.0, $relogio.Elapsed.TotalMilliseconds / $DuracaoMs)
    $sv = 1 - [math]::Pow((1 - $p), 3)
    $form.Opacity = $sv
    $form.Top     = $yFinal + [int][math]::Round($Deslize * (1 - $sv))
    if ($p -ge 1) { $animTimer.Stop(); $form.Opacity = 1; $form.Top = $yFinal }
})
$form.Add_Shown({ $form.Refresh(); $relogio.Start(); $animTimer.Start() })

[System.Windows.Forms.Application]::Run($form)

if ($mutex) { try { $mutex.ReleaseMutex() } catch {}; $mutex.Dispose() }
