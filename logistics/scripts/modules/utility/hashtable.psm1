# SPDX-License-Identifier: Apache-2.0
# Licensed to the Ed-Fi Alliance under one or more agreements.
# The Ed-Fi Alliance licenses this file to you under the Apache License, Version 2.0.
# See the LICENSE and NOTICES files in the project root for more information.

function ConvertTo-Hashtable {
    param(
        [Parameter(ValueFromPipeline = $true)]
        [PSObject] $Object
    )

    $result = @{ }

    $keys = $Object | Get-Member -MemberType NoteProperty | Select-Object -ExpandProperty Name

    foreach ($key in $keys) {
        if ($Object.$key -is [PSObject]) {
            $result[$key] = $Object.$key | ConvertTo-Hashtable
        }
        elseif ($Object.$key -is [Object[]]) {
            $result[$key] = @()
            for ($i = 0; $i -lt @($Object.$key).Count; $i++) {
                if ($Object.$key[$i] -is [PSObject]) {
                    $result[$key] += $Object.$key[$i] | ConvertTo-Hashtable
                } else {
                    $result[$key] += $Object.$key[$i]
                }
            }
        }
        else {
            $result[$key] = $Object.$key
        }
    }

    return $result
}

function Get-HashtableDeepClone {
    param(
        [Parameter(ValueFromPipeline = $true)]
        [Hashtable] $Hashtable
    )

    $result = @{ }

    foreach ($key in $Hashtable.Keys) {
        if ($Hashtable[$key] -is [Hashtable]) {
            $result[$key] = $Hashtable[$key] | Get-HashtableDeepClone
        }
        else {
            $result[$key] = $Hashtable[$key]
        }
    }

    return $result
}

$script:MergeWithDefault = { param($Key, $Left, $Right) return $Right[$Key] }

function Merge-HashtablesDeepRight {
    param(
        [Hashtable] $HashtableLeft,

        [Hashtable] $HashtableRight,

        [scriptblock] $MergeWith = $script:MergeWithDefault
    )

    $result = $HashtableLeft | Get-HashtableDeepClone

    foreach ($key in $HashtableRight.Keys) {
        if ($HashtableLeft[$key] -is [Hashtable] -and $HashtableRight[$key] -is [Hashtable]) {
            $result[$key] = (Merge-HashtablesDeepRight $HashtableLeft[$key] $HashtableRight[$key] $MergeWith)
        }
        else {
            $result[$key] = (& $MergeWith $key $HashtableLeft $HashtableRight)
        }
    }

    return $result
}

function Merge-Hashtables {
    param(
        [Hashtable[]] $Hashtables,

        [scriptblock] $MergeWith = $script:MergeWithDefault
    )

    $result = $Hashtables[0] | Get-HashtableDeepClone

    for ($i = 0; $i -lt @($Hashtables).Count; $i++) {
        $result = Merge-HashtablesDeepRight $result $Hashtables[$i + 1] $MergeWith
    }

    return $result
}

function Merge-HashtablesOrDefaults {
    param(
        [Hashtable[]] $Hashtables
    )

    $MergeWith = {
        param(
            $Key,

            $Left,

            $Right
        )

        if (-not ([string]::IsNullOrWhiteSpace($Left[$Key]))) { return $Left[$Key] }

        return (& $script:MergeWithDefault $Key $Left $Right)
    }

    return (Merge-Hashtables $Hashtables $MergeWith)
}

function Get-FlatHashtable {
    param(
        [hashtable] $Hashtable,

        [string] $Delimiter = ':'
    )

    $result = @{ }

    function Get-FlatObject {
        param(
            $Object,

            [string] $Name
        )

        if ($Object -is [Hashtable]) {
            foreach ($key in $Object.Keys) {
                Get-FlatObject $Object[$key] "$Name$key$Delimiter"
            }
        }
        elseif ($Object -is [Object[]]) {
            for ($i = 0; $i -lt @($Object).Count; $i++) {
                Get-FlatObject $Object[$i] "$Name$i$Delimiter"
            }
        }
        else {
            $result[$Name.Trim($Delimiter)] = $Object
        }
    }

    Get-FlatObject($Hashtable)

    return $result
}

function Test-SecretName {
    <#
    .description
        Returns whether a setting or parameter name is the name of a secret: it, or one of its ':'-separated parts (for
        a flattened setting), ends with PrivateKey, EncryptionKey, Password, Pwd, Secret(s), Token or Credential(s).
    #>
    param(
        [string] $Name
    )

    return @($Name -split ':' | Where-Object { $_ -match '(PrivateKey|EncryptionKey|Password|Pwd|Secrets?|Token|Credentials?)$' }).Count -gt 0
}

function Hide-ConnectionStringPassword {
    <#
    .description
        Returns the connection string with its password replaced by '***'. The password may be quoted and contain ';'.
        An empty password is left as it is, so that a missing password can still be seen. Also covers the
        comma-separated Redis configuration and user:password@host URIs.
    #>
    param(
        [string] $ConnectionString
    )

    $passwordValue = '("(?:[^"]|"")*"|''(?:[^'']|'''')*''|\{(?:[^}]|\}\})*\}|[^;]+)'

    # In the Redis configuration the options are separated by ',', so the password ends at the next ','. A URI password
    # may contain '/', and ends at the last '@' before the query or fragment.
    return $ConnectionString `
        -replace "(?i)((?:^|;)\s*(?:Password|Pwd)\s*=\s*)$passwordValue", '$1***' `
        -replace '(?i)(,\s*password\s*=\s*)[^,;]+', '$1***' `
        -replace '(?i)(://[^:/@\s]+:)[^@\s?#]+(@)', '$1***$2'
}

function Hide-SecretValue {
    <#
    .description
        Returns a copy of the value with secrets replaced by '***', for writing it to the log. The value is masked when
        its name is the name of a secret (see Test-SecretName) and it isn't empty. Hashtables and objects are masked by
        key, arrays item by item, connection string builders by their Password and Pwd keys, and strings by the password
        inside a connection string. The value itself is not changed. Masking the value before it is formatted matters:
        Format-Table -Wrap can split a value over lines, and then the CI's own secret masking doesn't recognize it.
    #>
    param(
        [string] $Name,

        $Value
    )

    if ($null -eq $Value) { return $Value }

    # A flag such as PlainTextSecrets has a secret's name but isn't a secret
    if ((Test-SecretName $Name) -and "$Value" -ne '' -and $Value -isnot [bool]) { return '***' }

    if ($Value -is [System.Data.Common.DbConnectionStringBuilder]) {
        $copy = New-Object System.Data.Common.DbConnectionStringBuilder
        # use the accessor methods: on a dictionary, PowerShell treats .ConnectionString as a key
        $copy.set_ConnectionString($Value.get_ConnectionString())
        foreach ($key in @($copy.Keys)) {
            if ($key -match '^(Password|Pwd)$' -and "$($copy[$key])" -ne '') { $copy[$key] = '***' }
        }
        return , $copy
    }

    if ($Value -is [System.Collections.IDictionary]) {
        # keep the order of an ordered dictionary
        $copy = if ($Value -is [System.Collections.Specialized.OrderedDictionary]) { [ordered]@{ } } else { @{ } }
        foreach ($key in @($Value.Keys)) {
            $copy[$key] = Hide-SecretValue $key $Value[$key]
        }
        return $copy
    }

    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $copy = [ordered]@{ }
        foreach ($property in $Value.PSObject.Properties) {
            $copy[$property.Name] = Hide-SecretValue $property.Name $property.Value
        }
        return [PSCustomObject] $copy
    }

    if ($Value -is [string]) {
        return Hide-ConnectionStringPassword $Value
    }

    if ($Value -is [System.Collections.IEnumerable]) {
        return , @(foreach ($item in $Value) { Hide-SecretValue $Name $item })
    }

    return $Value
}

function Hide-SecretSettings {
    <#
    .description
        Returns a copy of a flat hashtable (see Get-FlatHashtable) with secret values masked (see Hide-SecretValue).
    #>
    param(
        [Hashtable] $FlatHashtable
    )

    $result = @{ }

    foreach ($name in $FlatHashtable.Keys) {
        $result[$name] = Hide-SecretValue $name $FlatHashtable[$name]
    }

    return $result
}

function Write-FlatHashtable {
    <#
    .description
        Writes a hashtable as flat 'a:b:c value' lines, with secret values masked (see Hide-SecretSettings).
    #>
    param(
        [Parameter(ValueFromPipeline = $true)]
        [Hashtable] $Hashtable
    )

    (Hide-SecretSettings (Get-FlatHashtable ($Hashtable))).GetEnumerator() |
        Sort-Object -Property Name |
        Format-Table -HideTableHeaders -AutoSize -Wrap |
        Out-Host
}

function Get-UnFlatObject {
    param(
        [string] $Key,

        $Value,

        $Object,

        [string] $Delimiter = ':'
    )

    $firstKey, $remainingKeys = ($Key -split $Delimiter, 2)

    if (-not $Object.ContainsKey($firstKey)) {
        $Object[$firstKey] = @{ }
    }

    if ($remainingKeys) {
        $Object[$firstKey] = Get-UnFlatObject $remainingKeys $Value $Object[$firstKey] $Delimiter
    }
    else {
        $Object[$firstKey] = $Value
    }

    return $Object
}

function Convert-HashtableToArray {
    param(
        [Parameter(ValueFromPipeline = $true)]
        $Hashtable
    )

    if ($null -eq $Hashtable -or 0 -eq $Hashtable.Keys.Count) { return $Hashtable }

    $result = $null

    $keysAsIntegers = ($Hashtable.Keys | ForEach-Object { $_ -as [int] }) | Sort-Object -Unique
    $isConsecutiveIntegers = ($keysAsIntegers.Count -eq $Hashtable.Keys.Count) -and ($null -eq (Compare-Object $keysAsIntegers @(0..$keysAsIntegers[-1])))

    if ($isConsecutiveIntegers) {
        $result = @()
        foreach ($key in $keysAsIntegers) {
            if ($Hashtable[$key -as [string]] -is [Hashtable]) {
                $result += ($Hashtable[$key -as [string]] | Convert-HashtableToArray)
            }
            else {
                $result += $Hashtable[$key -as [string]]
            }
        }
    }
    else {
        $result = $Hashtable | Get-HashtableDeepClone
        foreach ($key in $Hashtable.Keys) {
            if ($Hashtable[$key] -is [Hashtable]) {
                $result[$key] = $Hashtable[$key] | Convert-HashtableToArray
            }
            else {
                $result[$key] = $Hashtable[$key]
            }
        }
    }

    return $result
}

function Get-UnFlatHashtable {
    param(
        [Hashtable] $Hashtable
    )

    $result = @{ }

    foreach ($key in $Hashtable.Keys) {
        $result = Get-UnFlatObject $key $Hashtable[$key] $result
    }

    return Convert-HashtableToArray($result)
}

Export-ModuleMember -Function *
