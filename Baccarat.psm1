Set-StrictMode -Version Latest

function Initialize-BaccaratSound {
    param([string]$CacheDir)

    if (-not (Test-Path -LiteralPath $CacheDir)) {
        New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null
    }

    $writeToneWav = {
        param(
            [string]$Path,
            [double[]]$Freqs,
            [int]$DurationMs,
            [double]$Volume = 0.28,
            [string]$WaveType = 'Sine'
        )
        $sampleRate = 44100
        $numSamples = [int]($sampleRate * ($DurationMs / 1000.0))
        $bytesPerSample = 2
        $dataSize = $numSamples * $bytesPerSample

        $ms = New-Object System.IO.MemoryStream
        $bw = New-Object System.IO.BinaryWriter($ms)

        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('RIFF'))
        $bw.Write([int](36 + $dataSize))
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('WAVE'))
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('fmt '))
        $bw.Write([int]16)
        $bw.Write([int16]1)
        $bw.Write([int16]1)
        $bw.Write([int]$sampleRate)
        $bw.Write([int]($sampleRate * $bytesPerSample))
        $bw.Write([int16]$bytesPerSample)
        $bw.Write([int16]16)
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('data'))
        $bw.Write([int]$dataSize)

        $rng = New-Object System.Random(42)
        for ($i = 0; $i -lt $numSamples; $i++) {
            $t = $i / [double]$sampleRate
            $progress = $i / [double][Math]::Max(1, $numSamples)
            $env = [Math]::Exp(-4.5 * $progress) * [Math]::Min(1.0, $i / 120.0)

            $sample = 0.0
            switch ($WaveType) {
                'Chip' {
                    $s1 = [Math]::Sin(2 * [Math]::PI * $Freqs[0] * $t)
                    $s2 = [Math]::Sin(2 * [Math]::PI * $Freqs[1] * $t) * 0.65
                    $noise = ($rng.NextDouble() * 2.0 - 1.0) * 0.12 * [Math]::Exp(-18.0 * $progress)
                    $sample = ($s1 + $s2 + $noise) * 0.55
                }
                'Card' {
                    $noise = ($rng.NextDouble() * 2.0 - 1.0) * [Math]::Exp(-24.0 * $progress)
                    $thump = [Math]::Sin(2 * [Math]::PI * 140 * $t) * [Math]::Exp(-14.0 * $progress)
                    $sample = ($noise * 0.75 + $thump * 0.35)
                }
                'Chord' {
                    $segCount = $Freqs.Count
                    $segIdx = [Math]::Min($segCount - 1, [int][Math]::Floor($progress * $segCount))
                    $f = $Freqs[$segIdx]
                    $sample = [Math]::Sin(2 * [Math]::PI * $f * $t) * 0.7 +
                              [Math]::Sin(2 * [Math]::PI * ($f * 1.5) * $t) * 0.2
                }
                default {
                    $sample = [Math]::Sin(2 * [Math]::PI * $Freqs[0] * $t)
                }
            }

            $val = [int16]([Math]::Max(-32767, [Math]::Min(32767, $sample * $env * $Volume * 32767)))
            $bw.Write($val)
        }

        $bw.Flush()
        [System.IO.File]::WriteAllBytes($Path, $ms.ToArray())
        $bw.Dispose()
        $ms.Dispose()
    }

    $paths = @{
        Chip = Join-Path $CacheDir 'chip.wav'
        Card = Join-Path $CacheDir 'card.wav'
        Win  = Join-Path $CacheDir 'win.wav'
        Lose = Join-Path $CacheDir 'lose.wav'
        Tie  = Join-Path $CacheDir 'tie.wav'
    }

    if (-not (Test-Path -LiteralPath $paths.Chip)) {
        & $writeToneWav -Path $paths.Chip -Freqs @(2350, 3480) -DurationMs 95 -Volume 0.35 -WaveType 'Chip'
    }
    if (-not (Test-Path -LiteralPath $paths.Card)) {
        & $writeToneWav -Path $paths.Card -Freqs @(140) -DurationMs 85 -Volume 0.42 -WaveType 'Card'
    }
    if (-not (Test-Path -LiteralPath $paths.Win)) {
        & $writeToneWav -Path $paths.Win -Freqs @(523.25, 659.25, 783.99, 1046.5) -DurationMs 520 -Volume 0.32 -WaveType 'Chord'
    }
    if (-not (Test-Path -LiteralPath $paths.Lose)) {
        & $writeToneWav -Path $paths.Lose -Freqs @(349.23, 311.13, 261.63) -DurationMs 460 -Volume 0.25 -WaveType 'Chord'
    }
    if (-not (Test-Path -LiteralPath $paths.Tie)) {
        & $writeToneWav -Path $paths.Tie -Freqs @(440, 440) -DurationMs 300 -Volume 0.24 -WaveType 'Chord'
    }

    return $paths
}

function New-BaccaratDefaultState {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Collections.Hashtable])]
    param([double]$StartingBankroll = 1000)

    if (-not $PSCmdlet.ShouldProcess('Baccarat default state', 'Create default state hashtable')) {
        return @{}
    }

    return @{
        SavedAt  = $null
        Bankroll = [double]$StartingBankroll
        Muted    = $false
        History  = @()
        Stats    = @{
            HandsPlayed   = 0
            PlayerWins    = 0
            BankerWins    = 0
            Ties          = 0
            UserWins      = 0
            UserLosses    = 0
            UserPushes    = 0
            TotalWagered  = 0.0
            TotalReturned = 0.0
            NetProfit     = 0.0
        }
    }
}

function Read-BaccaratState {
    param(
        [string]$Path,
        [double]$StartingBankroll = 1000
    )

    $defaults = New-BaccaratDefaultState -StartingBankroll $StartingBankroll
    if (-not (Test-Path -LiteralPath $Path)) {
        return $defaults
    }

    try {
        $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) { return $defaults }
        $loaded = $raw | ConvertFrom-Json -ErrorAction Stop

        if ($null -ne $loaded.Bankroll) { $defaults.Bankroll = [double]$loaded.Bankroll }
        if ($null -ne $loaded.Muted)    { $defaults.Muted    = [bool]$loaded.Muted }
        if ($null -ne $loaded.History)  { $defaults.History  = @($loaded.History | ForEach-Object { [string]$_ }) }
        if ($null -ne $loaded.SavedAt)  { $defaults.SavedAt  = [string]$loaded.SavedAt }

        if ($null -ne $loaded.Stats) {
            foreach ($key in @($defaults.Stats.Keys)) {
                $prop = $loaded.Stats.PSObject.Properties[$key]
                if ($null -ne $prop -and $null -ne $prop.Value) {
                    $defaults.Stats[$key] = if ($key -in @('TotalWagered', 'TotalReturned', 'NetProfit')) {
                        [double]$prop.Value
                    } else {
                        [int]$prop.Value
                    }
                }
            }
        }
    }
    catch {
        Write-Warning "Could not read Baccarat state from '$Path': $($_.Exception.Message)"
    }

    return $defaults
}

function New-BaccaratShoeArray {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Object[]])]
    param([int]$Decks = 6)

    if (-not $PSCmdlet.ShouldProcess("$Decks-deck Baccarat shoe", 'Create shuffled card shoe')) {
        return [object[]]@()
    }

    $suits = @(
        @{ Glyph = [char]0x2660; IsRed = $false }
        @{ Glyph = [char]0x2665; IsRed = $true  }
        @{ Glyph = [char]0x2666; IsRed = $true  }
        @{ Glyph = [char]0x2663; IsRed = $false }
    )
    $ranks = @('A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K')
    $total = $Decks * 52
    $cards = New-Object 'object[]' $total
    $idx = 0

    for ($d = 0; $d -lt $Decks; $d++) {
        foreach ($suit in $suits) {
            foreach ($rank in $ranks) {
                $val = switch ($rank) {
                    'A' { 1 }
                    { $_ -in @('10', 'J', 'Q', 'K') } { 0 }
                    default { [int]$rank }
                }
                $cards[$idx] = [PSCustomObject]@{
                    Rank  = $rank
                    Suit  = [string]$suit.Glyph
                    Value = $val
                    IsRed = [bool]$suit.IsRed
                }
                $idx++
            }
        }
    }

    $rng = New-Object System.Random
    for ($i = $cards.Length - 1; $i -gt 0; $i--) {
        $j = $rng.Next(0, $i + 1)
        $tmp = $cards[$i]
        $cards[$i] = $cards[$j]
        $cards[$j] = $tmp
    }

    return ,$cards
}

function Get-BaccaratHandTotal {
    param([object[]]$Cards)
    $sum = 0
    foreach ($c in $Cards) {
        if ($null -ne $c) { $sum += [int]$c.Value }
    }
    return ($sum % 10)
}

function Test-BankerDrawsThirdCard {
    param(
        [int]$BankerTotal,
        [bool]$PlayerStood,
        [Nullable[int]]$PlayerThirdCardValue
    )
    if ($PlayerStood) {
        return ($BankerTotal -le 5)
    }
    switch ($BankerTotal) {
        { $_ -le 2 } { return $true }
        3 { return ($PlayerThirdCardValue -ne 8) }
        4 { return ($PlayerThirdCardValue -in 2, 3, 4, 5, 6, 7) }
        5 { return ($PlayerThirdCardValue -in 4, 5, 6, 7) }
        6 { return ($PlayerThirdCardValue -in 6, 7) }
        default { return $false }
    }
}

function Start-BaccaratGame {
    <#
    .SYNOPSIS
        Launches the WPF Punto Banco Baccarat GUI.
    .DESCRIPTION
        Opens an interactive Baccarat table supporting click-and-drag chip betting,
        full third-card drawing rules, synthesized WAV sound effects, roadmap pips,
        and JSON persistence for bankroll, mute state, roadmap history, and stats.
    .PARAMETER StartingBankroll
        Initial bankroll used when no saved state exists or when reloading.
    .PARAMETER Decks
        Number of 52-card decks in the shoe.
    .PARAMETER StatePath
        Path to the JSON save file used to persist bankroll, settings, history, and stats.
    .PARAMETER ResetSavedState
        Deletes any existing saved state file before starting.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [double]$StartingBankroll = 1000,
        [int]$Decks = 6,
        [string]$StatePath = (Join-Path $env:LOCALAPPDATA 'Baccarat\state.json'),
        [switch]$ResetSavedState
    )

    if (-not $PSCmdlet.ShouldProcess('Baccarat WPF Window', 'Start interactive Baccarat game')) {
        return
    }

    if ($PSVersionTable.PSEdition -eq 'Core') {
        $null = [System.Reflection.Assembly]::LoadWithPartialName('System.Xml.ReaderWriter')
    }
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xml

    if ($ResetSavedState -and (Test-Path -LiteralPath $StatePath)) {
        [System.IO.File]::Delete($StatePath)
    }

    $saved = Read-BaccaratState -Path $StatePath -StartingBankroll $StartingBankroll

    $soundCache = Join-Path $env:TEMP 'BaccaratGUI_Sounds'
    $sounds = Initialize-BaccaratSound -CacheDir $soundCache

    $xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PowerShell Baccarat - Punto Banco"
        Width="1060" Height="780" MinWidth="920" MinHeight="700"
        WindowStartupLocation="CenterScreen"
        Background="#0B3B24" FontFamily="Segoe UI">
    <Window.Resources>
        <DropShadowEffect x:Key="CardShadow" BlurRadius="10" ShadowDepth="3" Opacity="0.45"/>
    </Window.Resources>

    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" Background="#072718" CornerRadius="10" Padding="14,10" BorderBrush="#266B49" BorderThickness="1">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="BACCARAT" Foreground="#F5C542" FontSize="22" FontWeight="Bold" Margin="0,0,12,0"/>
                    <TextBlock x:Name="TxtShoeInfo" Text="Shoe: 312 cards" Foreground="#A7D7BE" FontSize="13" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Grid.Column="1" Background="#10442B" CornerRadius="6" Padding="12,4" Margin="0,0,10,0">
                    <TextBlock x:Name="TxtBankroll" Text="Bankroll: $1,000" Foreground="White" FontSize="15" FontWeight="SemiBold"/>
                </Border>
                <ToggleButton x:Name="BtnMute" Grid.Column="2" Content="Sound: ON" Padding="12,6" Margin="0,0,10,0"
                              Background="#185A3A" Foreground="White" BorderBrush="#3FA372" FontWeight="SemiBold"/>
                <Button x:Name="BtnResetBankroll" Grid.Column="3" Content="Reload $1,000" Padding="12,6"
                        Background="#244B6E" Foreground="White" BorderThickness="0" FontWeight="SemiBold"/>
            </Grid>
        </Border>

        <Border Grid.Row="1" Margin="0,12,0,12" CornerRadius="18" BorderBrush="#C89D3C" BorderThickness="2" Padding="20">
            <Border.Background>
                <RadialGradientBrush Center="0.5,0.45" RadiusX="0.7" RadiusY="0.7">
                    <GradientStop Color="#166840" Offset="0"/>
                    <GradientStop Color="#0D472B" Offset="0.75"/>
                    <GradientStop Color="#082D1B" Offset="1"/>
                </RadialGradientBrush>
            </Border.Background>

            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <TextBlock x:Name="TxtStatus" Grid.Row="0" Text="Drag or click chips onto Player, Banker, or Tie to place your bet."
                           Foreground="#F7E39C" FontSize="17" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,0,0,12"/>

                <Grid Grid.Row="1">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="40"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <Border Grid.Column="0" Background="#14000000" CornerRadius="12" Padding="14" BorderBrush="#3D8A65" BorderThickness="1">
                        <StackPanel>
                            <DockPanel Margin="0,0,0,10">
                                <TextBlock Text="PLAYER" Foreground="#7FD8FF" FontSize="16" FontWeight="Bold"/>
                                <TextBlock x:Name="TxtPlayerScore" Text="0" Foreground="White" FontSize="18" FontWeight="Bold" HorizontalAlignment="Right"/>
                            </DockPanel>
                            <ItemsControl x:Name="PlayerCardsPanel">
                                <ItemsControl.ItemsPanel>
                                    <ItemsPanelTemplate>
                                        <StackPanel Orientation="Horizontal" HorizontalAlignment="Center"/>
                                    </ItemsPanelTemplate>
                                </ItemsControl.ItemsPanel>
                            </ItemsControl>
                        </StackPanel>
                    </Border>

                    <Border Grid.Column="2" Background="#14000000" CornerRadius="12" Padding="14" BorderBrush="#3D8A65" BorderThickness="1">
                        <StackPanel>
                            <DockPanel Margin="0,0,0,10">
                                <TextBlock Text="BANKER" Foreground="#FF9A9A" FontSize="16" FontWeight="Bold"/>
                                <TextBlock x:Name="TxtBankerScore" Text="0" Foreground="White" FontSize="18" FontWeight="Bold" HorizontalAlignment="Right"/>
                            </DockPanel>
                            <ItemsControl x:Name="BankerCardsPanel">
                                <ItemsControl.ItemsPanel>
                                    <ItemsPanelTemplate>
                                        <StackPanel Orientation="Horizontal" HorizontalAlignment="Center"/>
                                    </ItemsPanelTemplate>
                                </ItemsControl.ItemsPanel>
                            </ItemsControl>
                        </StackPanel>
                    </Border>
                </Grid>

                <Grid Grid.Row="2" Margin="0,16,0,0">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="14"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="14"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <Border x:Name="DropPlayer" Grid.Column="0" AllowDrop="True" CornerRadius="10" Padding="12"
                            Background="#1B3C52" BorderBrush="#52B2E8" BorderThickness="2" Cursor="Hand">
                        <StackPanel HorizontalAlignment="Center">
                            <TextBlock Text="PLAYER (1:1)" Foreground="#B8E6FF" FontWeight="Bold" FontSize="14" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="TxtBetPlayer" Text="$0" Foreground="White" FontSize="22" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,4,0,0"/>
                        </StackPanel>
                    </Border>

                    <Border x:Name="DropTie" Grid.Column="2" AllowDrop="True" CornerRadius="10" Padding="12"
                            Background="#3B3418" BorderBrush="#E5C158" BorderThickness="2" Cursor="Hand">
                        <StackPanel HorizontalAlignment="Center">
                            <TextBlock Text="TIE (8:1)" Foreground="#FFE799" FontWeight="Bold" FontSize="14" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="TxtBetTie" Text="$0" Foreground="White" FontSize="22" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,4,0,0"/>
                        </StackPanel>
                    </Border>

                    <Border x:Name="DropBanker" Grid.Column="4" AllowDrop="True" CornerRadius="10" Padding="12"
                            Background="#4D1E24" BorderBrush="#E86B78" BorderThickness="2" Cursor="Hand">
                        <StackPanel HorizontalAlignment="Center">
                            <TextBlock Text="BANKER (0.95:1)" Foreground="#FFC2C8" FontWeight="Bold" FontSize="14" HorizontalAlignment="Center"/>
                            <TextBlock x:Name="TxtBetBanker" Text="$0" Foreground="White" FontSize="22" FontWeight="Bold" HorizontalAlignment="Center" Margin="0,4,0,0"/>
                        </StackPanel>
                    </Border>
                </Grid>
            </Grid>
        </Border>

        <Border Grid.Row="2" Background="#072718" CornerRadius="10" Padding="14,10" BorderBrush="#266B49" BorderThickness="1">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <StackPanel x:Name="ChipRack" Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="CHIPS:" Foreground="#F5C542" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,12,0"/>
                    <Border Tag="5" Width="56" Height="56" CornerRadius="28" Background="#C92A2A" BorderBrush="#FFE3E3" BorderThickness="3" Margin="0,0,10,0" Cursor="Hand" Effect="{StaticResource CardShadow}">
                        <TextBlock Text="$5" Foreground="White" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <Border Tag="25" Width="56" Height="56" CornerRadius="28" Background="#2B8A3E" BorderBrush="#D3F9D8" BorderThickness="3" Margin="0,0,10,0" Cursor="Hand" Effect="{StaticResource CardShadow}">
                        <TextBlock Text="$25" Foreground="White" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <Border Tag="100" Width="56" Height="56" CornerRadius="28" Background="#1C1E21" BorderBrush="#F5C542" BorderThickness="3" Margin="0,0,10,0" Cursor="Hand" Effect="{StaticResource CardShadow}">
                        <TextBlock Text="$100" Foreground="#F5C542" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <Border Tag="500" Width="56" Height="56" CornerRadius="28" Background="#6741D9" BorderBrush="#F3D9FA" BorderThickness="3" Margin="0,0,10,0" Cursor="Hand" Effect="{StaticResource CardShadow}">
                        <TextBlock Text="$500" Foreground="White" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                </StackPanel>

                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnClearBet" Content="Clear Bets" Padding="14,10" Margin="0,0,8,0"
                            Background="#495057" Foreground="White" BorderThickness="0" FontWeight="Bold"/>
                    <Button x:Name="BtnRebet" Content="Rebet" Padding="14,10" Margin="0,0,8,0"
                            Background="#1971C2" Foreground="White" BorderThickness="0" FontWeight="Bold"/>
                    <Button x:Name="BtnDeal" Content="DEAL HAND" Padding="24,10"
                            Background="#E6A817" Foreground="#111" BorderThickness="0" FontSize="15" FontWeight="Bold"/>
                </StackPanel>
            </Grid>
        </Border>

        <Border Grid.Row="3" Margin="0,10,0,0" Background="#072718" CornerRadius="10" Padding="12,8" BorderBrush="#266B49" BorderThickness="1">
            <DockPanel>
                <TextBlock Text="ROADMAP: " Foreground="#A7D7BE" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,8,0"/>
                <ItemsControl x:Name="RoadmapPanel">
                    <ItemsControl.ItemsPanel>
                        <ItemsPanelTemplate>
                            <StackPanel Orientation="Horizontal"/>
                        </ItemsPanelTemplate>
                    </ItemsControl.ItemsPanel>
                </ItemsControl>
            </DockPanel>
        </Border>

        <Border Grid.Row="4" Margin="0,8,0,0" Background="#072718" CornerRadius="10" Padding="12,8" BorderBrush="#266B49" BorderThickness="1">
            <DockPanel>
                <TextBlock x:Name="TxtStats" Text="Hands: 0 | P: 0 | B: 0 | T: 0 | W/L/P: 0/0/0 | Wagered: $0 | Net: $0"
                           Foreground="#D3F9D8" FontSize="12" VerticalAlignment="Center"/>
                <TextBlock x:Name="TxtSavePath" Foreground="#7EA892" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center"/>
            </DockPanel>
        </Border>
    </Grid>
</Window>
'@

    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.IgnoreComments = $true
    $settings.IgnoreWhitespace = $true
    $stringReader = New-Object System.IO.StringReader($xamlText)
    $xmlReader = [System.Xml.XmlReader]::Create($stringReader, $settings)
    try {
        $window = [Windows.Markup.XamlReader]::Load($xmlReader)
    }
    finally {
        $xmlReader.Dispose()
        $stringReader.Dispose()
    }

    if ($null -eq $window) {
        throw 'Failed to load Baccarat XAML window.'
    }

    $controlNames = @(
        'TxtShoeInfo', 'TxtBankroll', 'TxtStatus', 'TxtPlayerScore', 'TxtBankerScore',
        'PlayerCardsPanel', 'BankerCardsPanel', 'RoadmapPanel', 'TxtStats', 'TxtSavePath',
        'DropPlayer', 'DropTie', 'DropBanker',
        'TxtBetPlayer', 'TxtBetTie', 'TxtBetBanker',
        'ChipRack', 'BtnClearBet', 'BtnRebet', 'BtnDeal', 'BtnMute', 'BtnResetBankroll'
    )
    $ctrl = @{}
    foreach ($name in $controlNames) {
        $found = $window.FindName($name)
        if ($null -eq $found) {
            throw "Required XAML control '$name' was not found."
        }
        $ctrl[$name] = $found
    }

    $historyInit = New-Object System.Collections.ArrayList
    foreach ($code in @($saved.History)) {
        if ($code -in @('P', 'B', 'T')) { [void]$historyInit.Add([string]$code) }
    }

    $state = @{
        Shoe          = (New-BaccaratShoeArray -Decks $Decks)
        ShoeIndex     = 0
        StartingBank  = [double]$StartingBankroll
        Decks         = [int]$Decks
        StatePath     = $StatePath
        Sounds        = $sounds
        Window        = $window
        Ctrl          = $ctrl
        Bankroll      = [double]$saved.Bankroll
        SelectedChip  = 25.0
        Bets          = @{ Player = 0.0; Banker = 0.0; Tie = 0.0 }
        LastBets      = @{ Player = 0.0; Banker = 0.0; Tie = 0.0 }
        History       = $historyInit
        Stats         = $saved.Stats
        IsDealing     = $false
        DragStart     = $null
        DragChip      = $null
        PlaySound     = $null
        UpdateUI      = $null
        PlaceBet      = $null
        DrawCard      = $null
        AddCard       = $null
        AddPip        = $null
        SaveState     = $null
        NewShoe       = { param([int]$d) New-BaccaratShoeArray -Decks $d }
        GetHandTotal  = { param([object[]]$cards) Get-BaccaratHandTotal -Cards $cards }
        BankerDraws   = { param([int]$bTotal, [bool]$stood, [Nullable[int]]$p3) Test-BankerDrawsThirdCard -BankerTotal $bTotal -PlayerStood $stood -PlayerThirdCardValue $p3 }
    }

    $state.SaveState = {
        param([string]$Path, [hashtable]$SaveData)
        try {
            if ([string]::IsNullOrWhiteSpace($Path)) { return }
            $dir = [System.IO.Path]::GetDirectoryName($Path)
            if (-not [string]::IsNullOrWhiteSpace($dir) -and -not [System.IO.Directory]::Exists($dir)) {
                [System.IO.Directory]::CreateDirectory($dir) | Out-Null
            }

            $payload = [ordered]@{
                SavedAt  = (Get-Date).ToString('o')
                Bankroll = [Math]::Round([double]$SaveData.Bankroll, 2)
                Muted    = [bool]$SaveData.Muted
                History  = @($SaveData.History)
                Stats    = [ordered]@{
                    HandsPlayed   = [int]$SaveData.Stats.HandsPlayed
                    PlayerWins    = [int]$SaveData.Stats.PlayerWins
                    BankerWins    = [int]$SaveData.Stats.BankerWins
                    Ties          = [int]$SaveData.Stats.Ties
                    UserWins      = [int]$SaveData.Stats.UserWins
                    UserLosses    = [int]$SaveData.Stats.UserLosses
                    UserPushes    = [int]$SaveData.Stats.UserPushes
                    TotalWagered  = [Math]::Round([double]$SaveData.Stats.TotalWagered, 2)
                    TotalReturned = [Math]::Round([double]$SaveData.Stats.TotalReturned, 2)
                    NetProfit     = [Math]::Round([double]$SaveData.Stats.NetProfit, 2)
                }
            }

            $json = $payload | ConvertTo-Json -Depth 5
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($Path, $json, $utf8NoBom)
        }
        catch {
            Write-Warning "Could not save Baccarat state to '$Path': $($_.Exception.Message)"
        }
    }

    $state.PlaySound = {
        param($ctx, [string]$Key)
        if ($ctx.Ctrl.BtnMute.IsChecked) { return }
        try {
            $player = New-Object System.Media.SoundPlayer($ctx.Sounds[$Key])
            $player.Play()
        }
        catch {
            Write-Verbose "Audio playback skipped for '$Key': $($_.Exception.Message)"
        }
    }

    $state.AddPip = {
        param($ctx, [string]$BadgeText)
        $badgeColor = switch ($BadgeText) {
            'P' { '#1C7ED6' }
            'B' { '#C92A2A' }
            default { '#D99B00' }
        }
        $pip = New-Object System.Windows.Controls.Border
        $pip.Width = 24; $pip.Height = 24; $pip.CornerRadius = New-Object System.Windows.CornerRadius(12)
        $pip.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString($badgeColor)
        $pip.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0)
        $pipLbl = New-Object System.Windows.Controls.TextBlock
        $pipLbl.Text = $BadgeText; $pipLbl.Foreground = [System.Windows.Media.Brushes]::White
        $pipLbl.FontWeight = [System.Windows.FontWeights]::Bold; $pipLbl.FontSize = 11
        $pipLbl.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
        $pipLbl.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
        $pip.Child = $pipLbl
        [void]$ctx.Ctrl.RoadmapPanel.Items.Add($pip)
    }

    $state.UpdateUI = {
        param($ctx)
        $remaining = [Math]::Max(0, $ctx.Shoe.Length - $ctx.ShoeIndex)
        $ctx.Ctrl.TxtBankroll.Text = "Bankroll: `$$([Math]::Round($ctx.Bankroll, 2).ToString('N0'))"
        $ctx.Ctrl.TxtShoeInfo.Text = "Shoe: $remaining cards"
        $ctx.Ctrl.TxtBetPlayer.Text = "`$$($ctx.Bets.Player.ToString('N0'))"
        $ctx.Ctrl.TxtBetTie.Text    = "`$$($ctx.Bets.Tie.ToString('N0'))"
        $ctx.Ctrl.TxtBetBanker.Text = "`$$($ctx.Bets.Banker.ToString('N0'))"

        $s = $ctx.Stats
        $netSign = if ($s.NetProfit -gt 0) { '+' } else { '' }
        $ctx.Ctrl.TxtStats.Text = "Hands: $($s.HandsPlayed) | P: $($s.PlayerWins) | B: $($s.BankerWins) | T: $($s.Ties) | W/L/P: $($s.UserWins)/$($s.UserLosses)/$($s.UserPushes) | Wagered: `$$([Math]::Round($s.TotalWagered,0).ToString('N0')) | Net: $netSign`$$([Math]::Round($s.NetProfit,2).ToString('N2'))"

        $hasBet = ($ctx.Bets.Player + $ctx.Bets.Banker + $ctx.Bets.Tie) -gt 0
        $ctx.Ctrl.BtnDeal.IsEnabled = (-not $ctx.IsDealing) -and $hasBet
        $ctx.Ctrl.BtnClearBet.IsEnabled = (-not $ctx.IsDealing) -and $hasBet
    }

    $state.AddCard = {
        param($ctx, [System.Windows.Controls.ItemsControl]$Panel, $Card)
        if ($null -eq $Card) { return }
        $border = New-Object System.Windows.Controls.Border
        $border.Width = 78
        $border.Height = 114
        $border.CornerRadius = New-Object System.Windows.CornerRadius(8)
        $border.Background = [System.Windows.Media.Brushes]::White
        $border.BorderBrush = [System.Windows.Media.Brushes]::DarkGray
        $border.BorderThickness = New-Object System.Windows.Thickness(1.5)
        $border.Margin = New-Object System.Windows.Thickness(5, 0, 5, 0)
        $border.Effect = $ctx.Window.Resources['CardShadow']

        $grid = New-Object System.Windows.Controls.Grid
        $color = if ($Card.IsRed) { [System.Windows.Media.Brushes]::Crimson } else { [System.Windows.Media.Brushes]::Black }

        $top = New-Object System.Windows.Controls.TextBlock
        $top.Text = "$($Card.Rank)`n$($Card.Suit)"
        $top.Foreground = $color
        $top.FontWeight = [System.Windows.FontWeights]::Bold
        $top.FontSize = 14
        $top.Margin = New-Object System.Windows.Thickness(6, 4, 0, 0)
        $top.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Left
        $top.VerticalAlignment = [System.Windows.VerticalAlignment]::Top

        $center = New-Object System.Windows.Controls.TextBlock
        $center.Text = $Card.Suit
        $center.Foreground = $color
        $center.FontSize = 32
        $center.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center
        $center.VerticalAlignment = [System.Windows.VerticalAlignment]::Center

        [void]$grid.Children.Add($top)
        [void]$grid.Children.Add($center)
        $border.Child = $grid
        [void]$Panel.Items.Add($border)
    }

    $state.PlaceBet = {
        param($ctx, [string]$Zone, [double]$Amount)
        if ($ctx.IsDealing -or $Amount -le 0) { return }
        if ($ctx.Bankroll -lt $Amount) {
            $ctx.Ctrl.TxtStatus.Text = "Insufficient bankroll for a `$$Amount bet."
            return
        }
        $ctx.Bankroll -= $Amount
        $ctx.Bets[$Zone] += $Amount
        & $ctx.PlaySound $ctx 'Chip'
        $ctx.Ctrl.TxtStatus.Text = "Placed `$$Amount on $Zone."
        & $ctx.UpdateUI $ctx
    }

    $state.DrawCard = {
        param($ctx)
        $remaining = $ctx.Shoe.Length - $ctx.ShoeIndex
        if ($remaining -lt 20) {
            $ctx.Shoe = & $ctx.NewShoe $ctx.Decks
            $ctx.ShoeIndex = 0
            $ctx.Ctrl.TxtStatus.Text = "Reshuffled a fresh $($ctx.Decks)-deck shoe."
        }
        $card = $ctx.Shoe[$ctx.ShoeIndex]
        $ctx.ShoeIndex++
        & $ctx.PlaySound $ctx 'Card'
        return $card
    }

    $ctrl.BtnMute.IsChecked = [bool]$saved.Muted
    $ctrl.BtnMute.Content = if ($ctrl.BtnMute.IsChecked) { 'Sound: OFF' } else { 'Sound: ON' }
    $ctrl.TxtSavePath.Text = "Save: $StatePath"

    foreach ($code in $state.History) {
        & $state.AddPip $state $code
    }

    foreach ($child in $ctrl.ChipRack.Children) {
        if ($child -is [System.Windows.Controls.Border]) {
            $chipDown = {
                param($src, $argsData)
                if ($state.IsDealing) { return }
                $state.DragStart = $argsData.GetPosition($null)
                $state.DragChip = [double]$src.Tag
                $state.SelectedChip = [double]$src.Tag
                $state.Ctrl.TxtStatus.Text = "Selected `$$($state.SelectedChip) chip - drag or click a betting zone."
            }.GetNewClosure()
            $child.Add_PreviewMouseLeftButtonDown($chipDown)

            $chipMove = {
                param($src, $argsData)
                if ($state.IsDealing -or $null -eq $state.DragStart -or $argsData.LeftButton -ne [System.Windows.Input.MouseButtonState]::Pressed) { return }
                $pos = $argsData.GetPosition($null)
                if ([Math]::Abs($pos.X - $state.DragStart.X) -gt 6 -or [Math]::Abs($pos.Y - $state.DragStart.Y) -gt 6) {
                    $data = New-Object System.Windows.DataObject('BaccaratChip', $state.DragChip)
                    [System.Windows.DragDrop]::DoDragDrop($src, $data, [System.Windows.DragDropEffects]::Copy) | Out-Null
                    $state.DragStart = $null
                    $state.DragChip = $null
                }
            }.GetNewClosure()
            $child.Add_MouseMove($chipMove)
        }
    }

    $zoneMap = @(
        @{ Border = $ctrl.DropPlayer; Name = 'Player'; Hover = '#2C6E96' }
        @{ Border = $ctrl.DropTie;    Name = 'Tie';    Hover = '#7A6824' }
        @{ Border = $ctrl.DropBanker; Name = 'Banker'; Hover = '#993440' }
    )

    foreach ($entry in $zoneMap) {
        $zoneBorder = $entry.Border
        $zoneName = $entry.Name
        $hoverHex = $entry.Hover
        $origBrush = $zoneBorder.Background
        $placeBetBlock = $state.PlaceBet
        $ctxRef = $state

        $onDragEnter = {
            param($src, $argsData)
            if ($argsData.Data.GetDataPresent('BaccaratChip')) {
                $src.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString($hoverHex)
                $argsData.Effects = [System.Windows.DragDropEffects]::Copy
            }
            $argsData.Handled = $true
        }.GetNewClosure()
        $zoneBorder.Add_DragEnter($onDragEnter)

        $onDragLeave = {
            param($src, $argsData)
            $src.Background = $origBrush
            $argsData.Handled = $true
        }.GetNewClosure()
        $zoneBorder.Add_DragLeave($onDragLeave)

        $onDrop = {
            param($src, $argsData)
            $src.Background = $origBrush
            if ($argsData.Data.GetDataPresent('BaccaratChip')) {
                $amt = [double]$argsData.Data.GetData('BaccaratChip')
                if ($placeBetBlock -is [scriptblock]) {
                    & $placeBetBlock $ctxRef $zoneName $amt
                }
            }
            $argsData.Handled = $true
        }.GetNewClosure()
        $zoneBorder.Add_Drop($onDrop)

        $onClick = {
            param($src, $argsData)
            if ($null -eq $src -or $null -eq $argsData) { return }
            if (-not $ctxRef.IsDealing -and $ctxRef.SelectedChip -gt 0 -and $placeBetBlock -is [scriptblock]) {
                & $placeBetBlock $ctxRef $zoneName $ctxRef.SelectedChip
            }
        }.GetNewClosure()
        $zoneBorder.Add_MouseLeftButtonUp($onClick)
    }

    $ctrl.BtnMute.Add_Click({
        $state.Ctrl.BtnMute.Content = if ($state.Ctrl.BtnMute.IsChecked) { 'Sound: OFF' } else { 'Sound: ON' }
    }.GetNewClosure())

    $ctrl.BtnClearBet.Add_Click({
        if ($state.IsDealing) { return }
        $state.Bankroll += ($state.Bets.Player + $state.Bets.Banker + $state.Bets.Tie)
        $state.Bets.Player = 0; $state.Bets.Banker = 0; $state.Bets.Tie = 0
        $state.Ctrl.TxtStatus.Text = 'Bets cleared.'
        & $state.UpdateUI $state
    }.GetNewClosure())

    $ctrl.BtnRebet.Add_Click({
        if ($state.IsDealing) { return }
        $totalLast = $state.LastBets.Player + $state.LastBets.Banker + $state.LastBets.Tie
        if ($totalLast -le 0) { $state.Ctrl.TxtStatus.Text = 'No previous bet to repeat.'; return }
        if ($state.Bankroll -lt $totalLast) { $state.Ctrl.TxtStatus.Text = 'Insufficient bankroll to rebet.'; return }
        $state.Bankroll -= $totalLast
        $state.Bets.Player = $state.LastBets.Player
        $state.Bets.Banker = $state.LastBets.Banker
        $state.Bets.Tie    = $state.LastBets.Tie
        & $state.PlaySound $state 'Chip'
        $state.Ctrl.TxtStatus.Text = "Repeated previous bet (`$$totalLast)."
        & $state.UpdateUI $state
    }.GetNewClosure())

    $ctrl.BtnResetBankroll.Add_Click({
        if ($state.IsDealing) { return }
        $state.Bankroll = [double]$state.StartingBank
        $state.Ctrl.TxtStatus.Text = "Bankroll reloaded to `$$($state.StartingBank)."
        & $state.UpdateUI $state
    }.GetNewClosure())

    $ctrl.BtnDeal.Add_Click({
        if ($state.IsDealing) { return }
        $state.IsDealing = $true
        $state.LastBets = @{
            Player = $state.Bets.Player
            Banker = $state.Bets.Banker
            Tie    = $state.Bets.Tie
        }
        & $state.UpdateUI $state

        $state.Ctrl.PlayerCardsPanel.Items.Clear()
        $state.Ctrl.BankerCardsPanel.Items.Clear()
        $state.Ctrl.TxtPlayerScore.Text = '0'
        $state.Ctrl.TxtBankerScore.Text = '0'

        $pCards = @()
        $bCards = @()

        $p1 = & $state.DrawCard $state; $pCards += $p1; & $state.AddCard $state $state.Ctrl.PlayerCardsPanel $p1
        $b1 = & $state.DrawCard $state; $bCards += $b1; & $state.AddCard $state $state.Ctrl.BankerCardsPanel $b1
        $p2 = & $state.DrawCard $state; $pCards += $p2; & $state.AddCard $state $state.Ctrl.PlayerCardsPanel $p2
        $b2 = & $state.DrawCard $state; $bCards += $b2; & $state.AddCard $state $state.Ctrl.BankerCardsPanel $b2

        $pTotal = & $state.GetHandTotal $pCards
        $bTotal = & $state.GetHandTotal $bCards

        $natural = ($pTotal -ge 8 -or $bTotal -ge 8)
        $playerStood = $true
        [Nullable[int]]$p3Val = $null

        if (-not $natural) {
            if ($pTotal -le 5) {
                $playerStood = $false
                $p3 = & $state.DrawCard $state
                $pCards += $p3
                & $state.AddCard $state $state.Ctrl.PlayerCardsPanel $p3
                $p3Val = [int]$p3.Value
                $pTotal = & $state.GetHandTotal $pCards
            }
            $bTotal = & $state.GetHandTotal $bCards
            if (& $state.BankerDraws $bTotal $playerStood $p3Val) {
                $b3 = & $state.DrawCard $state
                $bCards += $b3
                & $state.AddCard $state $state.Ctrl.BankerCardsPanel $b3
                $bTotal = & $state.GetHandTotal $bCards
            }
        }

        $state.Ctrl.TxtPlayerScore.Text = "$pTotal"
        $state.Ctrl.TxtBankerScore.Text = "$bTotal"

        $payout = 0.0
        $outcome = ''
        $badgeText = ''

        if ($pTotal -gt $bTotal) {
            $outcome = 'PLAYER WINS'
            $badgeText = 'P'
            $state.Stats.PlayerWins++
            if ($state.Bets.Player -gt 0) { $payout += $state.Bets.Player * 2.0 }
        }
        elseif ($bTotal -gt $pTotal) {
            $outcome = 'BANKER WINS'
            $badgeText = 'B'
            $state.Stats.BankerWins++
            if ($state.Bets.Banker -gt 0) { $payout += $state.Bets.Banker * 1.95 }
        }
        else {
            $outcome = 'TIE'
            $badgeText = 'T'
            $state.Stats.Ties++
            if ($state.Bets.Tie -gt 0) { $payout += $state.Bets.Tie * 9.0 }
            $payout += $state.Bets.Player + $state.Bets.Banker
        }

        $totalWagered = $state.Bets.Player + $state.Bets.Banker + $state.Bets.Tie
        $state.Bankroll += $payout

        $state.Stats.HandsPlayed++
        $state.Stats.TotalWagered  += $totalWagered
        $state.Stats.TotalReturned += $payout
        $delta = $payout - $totalWagered
        $state.Stats.NetProfit += $delta

        if ($payout -gt $totalWagered) {
            $state.Stats.UserWins++
            & $state.PlaySound $state 'Win'
            $state.Ctrl.TxtStatus.Text = "$outcome! You won `$$([Math]::Round($delta, 2))."
        }
        elseif ($payout -eq $totalWagered -and $totalWagered -gt 0) {
            $state.Stats.UserPushes++
            & $state.PlaySound $state 'Tie'
            $state.Ctrl.TxtStatus.Text = "$outcome - Bets pushed."
        }
        else {
            $state.Stats.UserLosses++
            & $state.PlaySound $state 'Lose'
            $state.Ctrl.TxtStatus.Text = "$outcome - Better luck next hand."
        }

        [void]$state.History.Add($badgeText)
        if ($state.History.Count -gt 60) {
            $state.History.RemoveAt(0)
            if ($state.Ctrl.RoadmapPanel.Items.Count -gt 0) { $state.Ctrl.RoadmapPanel.Items.RemoveAt(0) }
        }
        & $state.AddPip $state $badgeText

        $state.Bets.Player = 0; $state.Bets.Banker = 0; $state.Bets.Tie = 0
        $state.IsDealing = $false
        & $state.UpdateUI $state
    }.GetNewClosure())

    $window.Add_Closed({
        $refund = $state.Bets.Player + $state.Bets.Banker + $state.Bets.Tie
        $finalBankroll = [double]$state.Bankroll + $refund

        & $state.SaveState $state.StatePath @{
            Bankroll = $finalBankroll
            Muted    = [bool]$state.Ctrl.BtnMute.IsChecked
            History  = @($state.History)
            Stats    = $state.Stats
        }
    }.GetNewClosure())

    & $state.UpdateUI $state
    [void]$window.ShowDialog()
}

Export-ModuleMember -Function Start-BaccaratGame