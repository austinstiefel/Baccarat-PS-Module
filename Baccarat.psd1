@{
    RootModule        = 'Baccarat.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '7f1c3e2a-4b8d-4a9e-9c12-3d5e7f8a9b0c'
    Author            = 'Austin Stiefel'
    Description       = 'A fun PowerShell module that launches a WPF GUI window to play Baccarat (Punto Banco), with synthesized audio and persistent stats. Compatible with Windows PowerShell 5.1 and PowerShell 7+.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Start-BaccaratGame')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData = @{
        PSData = @{
            Tags       = @('Baccarat', 'Game', 'WPF', 'GUI', 'Windows', 'Audio')
            ProjectUri = 'https://github.com/austinstiefel/Baccarat-PS-Module'
            LicenseUri = 'https://github.com/austinstiefel/Baccarat-PS-Module/blob/main/LICENSE'
        }
    }
}