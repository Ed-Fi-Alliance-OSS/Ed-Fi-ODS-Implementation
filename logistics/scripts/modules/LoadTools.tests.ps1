# SPDX-License-Identifier: Apache-2.0
# Licensed to the Ed-Fi Alliance under one or more agreements.
# The Ed-Fi Alliance licenses this file to you under the Apache License, Version 2.0.
# See the LICENSE and NOTICES files in the project root for more information.

#requires -module Pester -version 5

BeforeAll { Import-Module -Force -Scope Global ($PSCommandPath.Replace('.tests.ps1', '.psm1')) }

# Hide-SecretArgument isn't exported, so the tests run inside the module
Describe 'Hide-SecretArgument' {
    It "masks the value after -s without changing the caller's arguments" {
        InModuleScope LoadTools {
            $arguments = @('-b', 'https://localhost:54746/', '-k', 'key', '-s', 'secret')

            $result = Hide-SecretArgument $arguments

            ($result -join ' ') | Should -Be '-b https://localhost:54746/ -k key -s ***'
            ($arguments -join ' ') | Should -Be '-b https://localhost:54746/ -k key -s secret'
        }
    }

    It "returns an empty array for no arguments" {
        InModuleScope LoadTools {
            (Hide-SecretArgument $null).Count | Should -Be 0
        }
    }
}
