#requires -Version 5.1
# Get-InstallerFailureHint lives in Scripts\Install-LiongardAgent.ps1, which runs an install
# when dot-sourced, so the function is loaded from the script's syntax tree instead.
BeforeAll {
    $scriptPath = Join-Path $PSScriptRoot '..\..\Scripts\Install-LiongardAgent.ps1'
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$null)
    $functions = $ast.FindAll({
            $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $args[0].Name -in @('Get-InstallerFailureHint', 'Get-TextFileContent')
        }, $true)
    foreach ($function in $functions) { . ([scriptblock]::Create($function.Extent.Text)) }

    function Get-ProxyHint([string]$LogText) {
        $log = New-TemporaryFile
        try {
            Set-Content -Path $log -Value $LogText
            @(Get-InstallerFailureHint -LogPath $log.FullName) | Where-Object { $_ -like 'MSI runtime proxy value*' }
        }
        finally { Remove-Item $log -Force }
    }
}

Describe 'Get-InstallerFailureHint proxy value' {
    It 'reports no proxy when ProxyUrl is empty and other arguments follow it' {
        # The argument line from an install into an environment named "RF SNMP Lab".
        Get-ProxyHint 'Command line: ProxyUrl="" LiongardEnvironment="RF SNMP Lab" LiongardDescription="lab host"' |
            Should -BeNullOrEmpty
    }

    It 'never reports the arguments after an empty ProxyUrl, such as the access secret' {
        Get-ProxyHint 'ProxyUrl="" LiongardAccessSecret=not-a-real-secret' | Should -BeNullOrEmpty
    }

    It 'reports only the quoted proxy value' {
        Get-ProxyHint 'ProxyUrl="http://proxy.example.test:3128" LiongardEnvironment="RF SNMP Lab"' |
            Should -Be 'MSI runtime proxy value: http://proxy.example.test:3128'
    }

    It 'finds the MSI property after an empty argument and masks its password' {
        Get-ProxyHint "ProxyUrl=`"`" LiongardEnvironment=`"x`"`nProperty(S): PROXYURL = http://bob:pw@proxy.example.test:3128" |
            Should -Be 'MSI runtime proxy value: http://bob:****@proxy.example.test:3128'
    }
}
