#requires -Version 5.1
BeforeAll {
    Import-Module "$PSScriptRoot\..\..\PSLiongard.psd1" -Force

    # Get-NetTCPConnection ships with the Windows NetTCPIP module only. Pester can
    # only mock a command that exists, so provide an empty stand-in elsewhere.
    if (-not (Get-Command -Name Get-NetTCPConnection -ErrorAction SilentlyContinue)) {
        $null = New-Item -Path 'function:global:Get-NetTCPConnection' -Value {
            param($State, $ErrorAction)
            $null = $State, $ErrorAction
        }
    }
}

Describe "Test-LiongardAgentProxy" {
    BeforeEach {
        Mock Write-Host -ModuleName PSLiongard {}
        Mock Start-Sleep -ModuleName PSLiongard {}
        Mock Get-Process -ModuleName PSLiongard {
            @(
                [PSCustomObject]@{ Id = 4242; ProcessName = 'roaragent' },
                [PSCustomObject]@{ Id = 7; ProcessName = 'explorer' }
            )
        }
    }

    Context "module surface" {
        It "is exported by the module manifest" {
            Get-Command -Module PSLiongard -Name Test-LiongardAgentProxy | Should -Not -BeNullOrEmpty
        }
    }

    Context "agent only talks to the proxy" {
        BeforeEach {
            Mock Get-NetTCPConnection -ModuleName PSLiongard {
                @(
                    [PSCustomObject]@{ OwningProcess = 4242; RemoteAddress = '10.0.0.5'; RemotePort = 3128 },
                    [PSCustomObject]@{ OwningProcess = 7; RemoteAddress = '198.51.100.20'; RemotePort = 443 }
                )
            }
        }

        It "does not throw and logs success" {
            { Test-LiongardAgentProxy -ProxyUrl 'http://10.0.0.5:3128' -DurationSeconds 1 -IntervalSeconds 1 } | Should -Not -Throw
            Should -Invoke Write-Host -ModuleName PSLiongard -ParameterFilter {
                $Object -match '\[SUCCESS\] No direct Liongard Agent HTTP/S connections detected'
            }
        }
    }

    Context "agent bypasses the proxy" {
        BeforeEach {
            Mock Get-NetTCPConnection -ModuleName PSLiongard {
                @(
                    [PSCustomObject]@{ OwningProcess = 4242; RemoteAddress = '10.0.0.5'; RemotePort = 3128 },
                    [PSCustomObject]@{ OwningProcess = 4242; RemoteAddress = '203.0.113.10'; RemotePort = 443 }
                )
            }
        }

        It "throws the proxy assertion error" {
            { Test-LiongardAgentProxy -ProxyUrl 'http://10.0.0.5:3128' -DurationSeconds 1 -IntervalSeconds 1 } |
                Should -Throw -ExpectedMessage 'Agent has direct established HTTP/S connections*'
        }

        It "logs the offending connection at ERROR level" {
            { Test-LiongardAgentProxy -ProxyUrl 'http://10.0.0.5:3128' -DurationSeconds 1 -IntervalSeconds 1 } | Should -Throw
            Should -Invoke Write-Host -ModuleName PSLiongard -ParameterFilter {
                $Object -match '\[ERROR\]' -and $Object -match '203\.0\.113\.10' -and $ForegroundColor -eq 'Red'
            }
        }
    }

    Context "agent process is not running" {
        BeforeEach {
            Mock Get-Process -ModuleName PSLiongard {
                @([PSCustomObject]@{ Id = 7; ProcessName = 'explorer' })
            }
            Mock Get-NetTCPConnection -ModuleName PSLiongard {}
        }

        It "throws when no agent process is seen in the sampling window" {
            { Test-LiongardAgentProxy -ProxyUrl 'http://10.0.0.5:3128' -DurationSeconds 0 -IntervalSeconds 1 } |
                Should -Throw -ExpectedMessage 'Could not find Liongard agent process*'
        }
    }
}
