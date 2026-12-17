<#
.SYNOPSIS
    Popup que divulga a nova edição do FirstNews, no visual novo.
.DESCRIPTION
    - Só o botão abre o link; o "X" fecha sem abrir; fecha sozinho após 1 minuto
    - Ligar/desligar e horário ficam no manifest
    -Teste : não abre o link, só escreve no console o que faria
    -Foto  : salva a imagem na pasta indicada e sai
.NOTAS
    Windows PowerShell 5.1 (STA), na sessão do usuário. UTF-8 com BOM: se
    reeditar, mantenha a codificação, senão os acentos quebram.
#>
param([switch]$Teste, [string]$Foto)

# ====================== CONFIGURACAO ======================
$UrlAoClicar = "https://firstdecisioncombr.sharepoint.com/SitePages/firstnews.aspx?d=wafbf9ced9f0a4e6195b0930ab56d7cba&csf=1&web=2&share=IQDtnL-vCp9hTpWwkwq1bXy6AZMZPpLP2L8a1QV9n31W9is&e=BMAXoh"
$Popup = @{
    Titulo         = "A nova edição do FirstNews já está no ar!"
    Botoes         = @(@{ Texto = "Clique aqui para conferir"; Primario = $true; Acao = {
        if ($Teste) { "abriria: $UrlAoClicar" | Out-Host } else { try { Start-Process $UrlAoClicar } catch {} }
        $janela.Close()
    } })
    TempoAutoFecha = 60   # segundos; 0 = não fecha sozinho
}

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
    $janela.FindName('titulo').Text = $Titulo.Replace('-', $h)
    $janela.FindName('texto').Text = $Texto.Replace('-', $h)
    $janela.FindName('texto').Visibility = $(if ($Texto) { 'Visible' } else { 'Collapsed' })
    $janela.FindName('aviso').Text = $Aviso
    $janela.FindName('caixaAviso').Visibility = $(if ($Aviso) { 'Visible' } else { 'Collapsed' })
    Set-QuebraFD $janela.FindName('titulo') 412 -Titulo
    if ($Texto) { Set-QuebraFD $janela.FindName('texto') 412 }
    if ($Aviso) { Set-QuebraFD $janela.FindName('aviso') 384 }
    $linhas = $janela.FindName('botoes'); $linhas.Children.Clear()
    # até 2 botões: uma linha; 3 ou mais: principal em cima e os outros embaixo
    if ($Botoes.Count -gt 2) { $grupos = @(, @($Botoes | Where-Object { $_.Primario })) + @(, @($Botoes | Where-Object { -not $_.Primario })) }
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

if ($Foto) { Show-PopupFD @Popup -Foto (Join-Path (Resolve-Path $Foto).Path 'firstnews.png'); return }
Show-PopupFD @Popup
if ($Teste) { "Fechado por: $FechouPor" }
