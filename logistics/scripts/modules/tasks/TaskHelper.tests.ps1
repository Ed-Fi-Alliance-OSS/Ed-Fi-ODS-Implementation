# SPDX-License-Identifier: Apache-2.0
# Licensed to the Ed-Fi Alliance under one or more agreements.
# The Ed-Fi Alliance licenses this file to you under the Apache License, Version 2.0.
# See the LICENSE and NOTICES files in the project root for more information.

#requires -module Pester -version 5

BeforeAll { Import-Module -Force -Scope Global ($PSCommandPath.Replace('.tests.ps1', '.psm1')) }

Describe 'Hide-SecretValue' {
    It "masks values whose name is a secret" {
        Hide-SecretValue 'MssqlSaPassword' 'sa-password' | Should -Be '***'
        Hide-SecretValue 'PrivateKey' 'private' | Should -Be '***'
        Hide-SecretValue 'apiSecret' 'secret' | Should -Be '***'
    }

    It "keeps other values and empty secrets" {
        Hide-SecretValue 'Engine' 'SQLServer' | Should -Be 'SQLServer'
        Hide-SecretValue 'MssqlSaPassword' '' | Should -Be ''
        Hide-SecretValue 'Force' $true | Should -Be $true
    }

    It "masks the password in a connection string" {
        Hide-SecretValue 'ConnectionString' 'server=(local);user id=sa;pwd=p@ss;database=EdFi_Admin' |
            Should -Be 'server=(local);user id=sa;pwd=***;database=EdFi_Admin'
    }

    It "masks the password keys of a connection string builder without changing the original" {
        $csb = New-Object System.Data.Common.DbConnectionStringBuilder
        $csb.set_ConnectionString('server=(local);user id=sa;password=p@ss;Uid=sa;Pwd=p@ss')

        $result = Hide-SecretValue 'CSB' $csb

        $result['password'] | Should -Be '***'
        $result['Pwd'] | Should -Be '***'
        $result['server'] | Should -Be '(local)'
        $csb['Pwd'] | Should -Be 'p@ss'
    }

    It "masks secrets in nested hashtables without changing the original" {
        $settings = @{
            MssqlSaPassword = 'sa-password'
            ApiSettings     = @{ OdsConnectionStringEncryptionKey = 'aes'; Engine = 'SQLServer' }
        }

        $result = Hide-SecretValue 'Settings' $settings

        $result.MssqlSaPassword | Should -Be '***'
        $result.ApiSettings.OdsConnectionStringEncryptionKey | Should -Be '***'
        $result.ApiSettings.Engine | Should -Be 'SQLServer'
        $settings.MssqlSaPassword | Should -Be 'sa-password'
    }
}

Describe 'Write-InvocationInfo' {
    It "does not write secret parameter values" {
        function Invoke-Something([hashtable] $Settings, [string] $MssqlSaPassword, [string] $Engine) {
            Write-InvocationInfo $MyInvocation
        }
        $global:writtenToHost = @()
        Mock Out-Host -ModuleName TaskHelper { $global:writtenToHost += $InputObject }
        Mock Write-Host -ModuleName TaskHelper { }

        # long enough for Format-Table -Wrap to split it over lines
        $longPassword = 'a-long-password-' * 20
        Invoke-Something -Settings @{ MssqlSaPassword = $longPassword } -MssqlSaPassword $longPassword -Engine 'SQLServer'
        $output = ($global:writtenToHost | Out-String -Width 80) -replace '\s', ''
        Remove-Variable -Name writtenToHost -Scope Global

        $output | Should -Not -Match 'a-long-password'
        $output | Should -Match 'SQLServer'
    }
}
