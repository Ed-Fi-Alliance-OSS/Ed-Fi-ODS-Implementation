# SPDX-License-Identifier: Apache-2.0
# Licensed to the Ed-Fi Alliance under one or more agreements.
# The Ed-Fi Alliance licenses this file to you under the Apache License, Version 2.0.
# See the LICENSE and NOTICES files in the project root for more information.

#requires -module Pester -version 5

BeforeAll { Import-Module -Force -Scope Global ($PSCommandPath.Replace('.tests.ps1', '.psm1')) }

Describe 'Write-InvocationInfo' {
    BeforeEach {
        $global:writtenToHost = @()
        Mock Out-Host -ModuleName TaskHelper { $global:writtenToHost += $InputObject }
        Mock Write-Host -ModuleName TaskHelper { }
    }

    AfterEach { Remove-Variable -Name writtenToHost -Scope Global -ErrorAction SilentlyContinue }

    It "does not write secret parameter values, and the function still gets them" {
        function Invoke-Something([hashtable] $Settings, [string] $MssqlSaPassword, [string] $Engine) {
            Write-InvocationInfo $MyInvocation
            $global:receivedPassword = $MssqlSaPassword
            $global:receivedSettingsPassword = $Settings.MssqlSaPassword
        }

        # long enough for Format-Table -Wrap to split it over lines
        $longPassword = 'a-long-password-' * 20
        Invoke-Something -Settings @{ MssqlSaPassword = $longPassword } -MssqlSaPassword $longPassword -Engine 'SQLServer'
        $output = ($global:writtenToHost | Out-String -Width 80) -replace '\s', ''

        $output | Should -Not -Match 'a-long-password'
        $output | Should -Match 'SQLServer'
        $global:receivedPassword | Should -Be $longPassword
        $global:receivedSettingsPassword | Should -Be $longPassword
        Remove-Variable -Name receivedPassword, receivedSettingsPassword -Scope Global
    }
}

Describe 'Write-HashtableInfo' {
    BeforeEach {
        $global:writtenToHost = @()
        Mock Out-Host -ModuleName TaskHelper { $global:writtenToHost += $InputObject }
    }

    AfterEach { Remove-Variable -Name writtenToHost -Scope Global -ErrorAction SilentlyContinue }

    It "does not write secret values and doesn't change the hashtable" {
        $config = @{ apiKey = 'api-key-value'; apiSecret = 'api-secret-value' }

        Write-HashtableInfo $config
        $output = $global:writtenToHost | Out-String

        $output | Should -Not -Match 'api-secret-value'
        $output | Should -Match 'api-key-value'
        $config.apiSecret | Should -Be 'api-secret-value'
    }
}
