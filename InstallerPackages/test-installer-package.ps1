# SPDX-License-Identifier: Apache-2.0
# Licensed to the Ed-Fi Alliance under one or more agreements.
# The Ed-Fi Alliance licenses this file to you under the Apache License, Version 2.0.
# See the LICENSE and NOTICES files in the project root for more information.

#requires -version 5

<#
.SYNOPSIS
    Checks that an installer package contains every module that its installer script imports.

.DESCRIPTION
    Reads the package without importing the installer, because the installers target Windows and
    the packages are built on Linux. Throws an error that lists the missing modules.

.EXAMPLE
    ./test-installer-package.ps1 -PackageFile ./EdFi.Suite3.Installer.WebApi.7.3.1.nupkg
#>
[CmdletBinding()]
param (
    # Full path to the installer .nupkg file.
    [string]
    [Parameter(Mandatory = $true)]
    $PackageFile
)
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.IO.Compression.FileSystem

$package = [System.IO.Compression.ZipFile]::OpenRead($PackageFile)

try {
    $installer = $package.Entries | Where-Object { $_.FullName -like "Install-*.psm1" }

    if (@($installer).Count -ne 1) {
        throw "Expected one Install-*.psm1 file in the root of $PackageFile, found $(@($installer).Count)."
    }

    $reader = New-Object System.IO.StreamReader($installer.Open())
    $content = $reader.ReadToEnd()
    $reader.Dispose()

    $importPattern = '(?m)^\s*Import-Module\s.*?\$PSScriptRoot[\\/](?<path>[^\s"'']+\.psm1)'
    $importedModules = [regex]::Matches($content, $importPattern) | ForEach-Object { $_.Groups["path"].Value.Replace("\", "/") }

    if (-not $importedModules) {
        throw "No module imports were found in $($installer.FullName)."
    }

    $missingModules = $importedModules | Where-Object { $_ -notin $package.Entries.FullName }

    if ($missingModules) {
        throw "$PackageFile is missing modules that $($installer.FullName) imports: $($missingModules -join ', ')"
    }

    Write-Host "$($installer.FullName): the $(@($importedModules).Count) imported modules are in the package."
}
finally {
    $package.Dispose()
}
