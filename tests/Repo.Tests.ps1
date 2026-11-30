# Pester 5 tests. Run:  Invoke-Pester -Path tests
# They run on Windows PowerShell 5.1, PowerShell 7 and (for development) on Linux/macOS.
# On non-Windows hosts the diagnose modules find no data; the tests then prove that nothing throws.

BeforeDiscovery {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Ps1Files = @(Get-ChildItem -Path (Join-Path $Root 'scripts'), (Join-Path $Root 'bootstrap'), (Join-Path $Root 'tests') -Recurse -Filter '*.ps1' |
            ForEach-Object { @{ Name = $_.FullName.Substring($Root.Length + 1); Path = $_.FullName } })
    $script:JsonFiles = @(Get-ChildItem -Path (Join-Path $Root 'config'), (Join-Path $Root '.claude') -Recurse -Filter '*.json' |
            ForEach-Object { @{ Name = $_.FullName.Substring($Root.Length + 1); Path = $_.FullName } })
    $script:AsciiFiles = @(Get-ChildItem -Path $Root -Recurse -Include '*.ps1', '*.cmd' -File |
            Where-Object { $_.FullName -notmatch '[\\/]berichte[\\/]' } |
            ForEach-Object { @{ Name = $_.FullName.Substring($Root.Length + 1); Path = $_.FullName } })
    $script:CmdFiles = @($AsciiFiles | Where-Object { $_.Name -match '\.cmd$' })
}

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    . (Join-Path (Join-Path (Join-Path $Root 'scripts') 'lib') 'Common.ps1')
    . (Join-Path (Join-Path (Join-Path $Root 'scripts') 'lib') 'Junk.ps1')
    $script:Catalog = Get-Content -LiteralPath (Join-Path (Join-Path $Root 'config') 'befunde.de.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:Shell = (Get-Process -Id $PID).Path
    function New-TestDir {
        $p = Join-Path ([System.IO.Path]::GetTempPath()) ('pcsupport-' + [guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $p -Force)
        return $p
    }
}

Describe 'Skripte' {
    It '<Name> ist syntaktisch korrekt' -ForEach $Ps1Files {
        $tokens = $null; $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
        @($errors | ForEach-Object { "$($_.Extent.StartLineNumber): $($_.Message)" }) | Should -BeNullOrEmpty
    }

    It '<Name> enthaelt nur ASCII (Windows PowerShell 5.1 liest Dateien ohne BOM als ANSI)' -ForEach $AsciiFiles {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }

    It '<Name> hat CRLF-Zeilenenden (cmd.exe braucht sie)' -ForEach $CmdFiles {
        $text = [System.IO.File]::ReadAllText($Path)
        ([regex]::Matches($text, "(?<!`r)`n")).Count | Should -Be 0
        $text | Should -Match "`r`n"
    }

    It '<Name> nutzt keine Syntax jenseits von PowerShell 5.1 und hat keine Analyzer-Fehler' -ForEach $Ps1Files {
        if (-not (Get-Module -ListAvailable PSScriptAnalyzer)) { Set-ItResult -Skipped -Because 'PSScriptAnalyzer nicht installiert'; return }
        $settings = @{
            Severity = @('Error')
            Rules    = @{ PSUseCompatibleSyntax = @{ Enable = $true; TargetVersions = @('5.1') } }
        }
        $issues = @(Invoke-ScriptAnalyzer -Path $Path -Settings $settings) + @(Invoke-ScriptAnalyzer -Path $Path -IncludeRule 'PSUseCompatibleSyntax' -Settings @{ Rules = @{ PSUseCompatibleSyntax = @{ Enable = $true; TargetVersions = @('5.1') } } })
        @($issues | ForEach-Object { "$($_.Line): [$($_.RuleName)] $($_.Message)" } | Select-Object -Unique) | Should -BeNullOrEmpty
    }
}

Describe 'Ein-Befehl-Start' {
    It 'README, Einrichtung und Get-Support.ps1 nennen dieselbe Adresse' {
        $script = Get-Content -LiteralPath (Join-Path (Join-Path $Root 'bootstrap') 'Get-Support.ps1') -Raw
        $m = [regex]::Match($script, "\`$repo = '([^']+)'")
        $m.Success | Should -BeTrue
        $url = 'https://raw.githubusercontent.com/' + $m.Groups[1].Value + '/main/bootstrap/Get-Support.ps1'
        (Get-Content -LiteralPath (Join-Path $Root 'README.md') -Raw) | Should -Match ([regex]::Escape($url))
        (Get-Content -LiteralPath (Join-Path (Join-Path $Root 'docs') 'EINRICHTUNG.md') -Raw) | Should -Match ([regex]::Escape($url))
    }
    It '.gitignore schliesst Kundendaten aus (Repo ist oeffentlich)' {
        $ignore = Get-Content -LiteralPath (Join-Path $Root '.gitignore') -Raw
        $ignore | Should -Match '(?m)^berichte/\*/\r?$'
        $ignore | Should -Match '(?m)^kunden/\*\r?$'
    }
}

Describe 'Konfiguration' {
    It '<Name> ist gueltiges JSON' -ForEach $JsonFiles {
        { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json } | Should -Not -Throw
    }

    It 'jede im Code verwendete Befund-ID steht im Katalog' {
        $used = @()
        foreach ($f in Get-ChildItem -Path (Join-Path $Root 'scripts') -Recurse -Filter '*.ps1') {
            $text = Get-Content -LiteralPath $f.FullName -Raw
            $used += @([regex]::Matches($text, "Add-Finding \`$f '([A-Z0-9_]+)'") | ForEach-Object { $_.Groups[1].Value })
            $used += @([regex]::Matches($text, "Id = '([A-Z][A-Z0-9_]+)'; Severity") | ForEach-Object { $_.Groups[1].Value })
        }
        $used = @($used | Select-Object -Unique)
        $used.Count | Should -BeGreaterThan 80
        $known = @($Catalog.befunde.PSObject.Properties | ForEach-Object { $_.Name })
        @($used | Where-Object { $known -notcontains $_ }) | Should -BeNullOrEmpty
        @($known | Where-Object { $used -notcontains $_ }) | Should -BeNullOrEmpty
    }

    It 'jeder Katalogeintrag ist vollstaendig und verweist nur auf vorhandene Skripte' {
        foreach ($p in $Catalog.befunde.PSObject.Properties) {
            $p.Value.titel | Should -Not -BeNullOrEmpty -Because $p.Name
            $p.Value.empfehlung | Should -Not -BeNullOrEmpty -Because $p.Name
            @(0, 1, 2, 3) | Should -Contain $p.Value.stufe -Because $p.Name
            $m = [regex]::Match("$($p.Value.aktion)", '^(scripts/[A-Za-z0-9/\-]+\.ps1)')
            if ($m.Success) { Test-Path -LiteralPath (Join-Path $Root $m.Groups[1].Value) | Should -BeTrue -Because "$($p.Name) -> $($m.Groups[1].Value)" }
        }
    }

    It 'Regex-Muster in Autostart- und Bloatware-Regeln sind gueltig' {
        foreach ($file in @('autostart-hinweise.json', 'bloatware.json')) {
            $j = Get-Content -LiteralPath (Join-Path (Join-Path $Root 'config') $file) -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($r in $j.regeln) { { [void]('x' -match $r.muster) } | Should -Not -Throw -Because $r.muster }
        }
    }

    It 'stuft bekannte Beispiele richtig ein' {
        $j = Get-Content -LiteralPath (Join-Path (Join-Path $Root 'config') 'autostart-hinweise.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        function Get-Class($text) { foreach ($r in $j.regeln) { if ($text -match $r.muster) { return $r.einstufung } } return 'unbekannt' }
        Get-Class 'SecurityHealth C:\Windows\System32\SecurityHealthSystray.exe Microsoft' | Should -Be 'behalten'
        Get-Class 'Synology Drive Client' | Should -Be 'behalten'
        Get-Class 'Spotify C:\Users\x\AppData\Roaming\Spotify\Spotify.exe' | Should -Be 'entbehrlich'
        Get-Class 'OneDrive' | Should -Be 'pruefen'
        $b = Get-Content -LiteralPath (Join-Path (Join-Path $Root 'config') 'bloatware.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        function Get-Cat($text) { foreach ($r in $b.regeln) { if ($text -match $r.muster) { return $r.kategorie } } return $null }
        Get-Cat 'Adobe Flash Player 32 NPAPI' | Should -Be 'eol'
        Get-Cat 'Driver Booster 11' | Should -Be 'pup'
        Get-Cat 'Mozilla Firefox (x64 de)' | Should -BeNullOrEmpty
        Get-Cat 'Microsoft 365 Apps for Business - de-de' | Should -BeNullOrEmpty
    }
}

Describe 'Bibliothek' {
    It 'Get-ExePathFromCommand versteht Anfuehrungszeichen, Argumente und Leerzeichen' {
        Get-ExePathFromCommand '"C:\Program Files\App\app.exe" --minimized' | Should -Be 'C:\Program Files\App\app.exe'
        Get-ExePathFromCommand 'C:\Program Files\App\app.exe /background' | Should -Be 'C:\Program Files\App\app.exe'
        Get-ExePathFromCommand 'C:\Tools\x.exe' | Should -Be 'C:\Tools\x.exe'
        Get-ExePathFromCommand '' | Should -BeNullOrEmpty
    }

    It 'Invoke-Safe und Get-Cim liefern bei Fehlern leere Arrays statt $null-Elementen' {
        @(Invoke-Safe { throw 'x' }).Count | Should -Be 0
        @(Invoke-Safe { throw 'x' } @()).Count | Should -Be 0
        (Invoke-Safe { throw 'x' } 'fallback') | Should -Be 'fallback'
        @(Get-Cim 'Klasse_Die_Es_Nicht_Gibt').Count | Should -Be 0
    }

    It 'Test-SafeJunkPath laesst nur Cache-/Temp-Orte zu' {
        Test-SafeJunkPath 'C:\Users\anna\AppData\Local\Temp' | Should -BeTrue
        Test-SafeJunkPath 'C:\Windows\Temp' | Should -BeTrue
        Test-SafeJunkPath 'C:\Users\anna\AppData\Local\Google\Chrome\User Data\Default\Cache' | Should -BeTrue
        Test-SafeJunkPath 'C:\Windows\SoftwareDistribution\Download' | Should -BeTrue
        Test-SafeJunkPath 'C:\Users\anna\Documents' | Should -BeFalse
        Test-SafeJunkPath 'C:\Users\anna\Downloads' | Should -BeFalse
        Test-SafeJunkPath 'C:\Users\anna' | Should -BeFalse
        Test-SafeJunkPath 'C:\Windows' | Should -BeFalse
        Test-SafeJunkPath 'C:\' | Should -BeFalse
        Test-SafeJunkPath '' | Should -BeFalse
    }

    Context 'Remove-JunkTree' {
        BeforeEach {
            $script:Base = New-TestDir
            $script:Temp = Join-Path $Base 'Temp'
            $script:Keep = Join-Path $Base 'Dokumente'
            [void](New-Item -ItemType Directory -Path $Temp, $Keep, (Join-Path $Temp 'alt'), (Join-Path $Temp 'neu') -Force)
            Set-Content -LiteralPath (Join-Path $Keep 'wichtig.txt') -Value 'bleibt'
            Set-Content -LiteralPath (Join-Path $Temp 'alt.tmp') -Value 'x'
            Set-Content -LiteralPath (Join-Path (Join-Path $Temp 'alt') 'a.tmp') -Value 'x'
            Set-Content -LiteralPath (Join-Path (Join-Path $Temp 'neu') 'frisch.tmp') -Value 'x'
            $old = (Get-Date).AddDays(-10)
            foreach ($p in @((Join-Path $Temp 'alt.tmp'), (Join-Path (Join-Path $Temp 'alt') 'a.tmp'), (Join-Path $Temp 'alt'))) {
                $i = Get-Item -LiteralPath $p
                $i.CreationTime = $old
                $i.LastWriteTime = $old
            }
        }
        AfterEach { Remove-Item -LiteralPath $Base -Recurse -Force -ErrorAction SilentlyContinue }

        It 'loescht nur Dateien, die aelter als das Mindestalter sind' {
            $r = Remove-JunkTree -Path $Temp -MinAgeDays 2
            $r.Deleted | Should -Be 2
            Test-Path -LiteralPath (Join-Path $Temp 'alt.tmp') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $Temp 'alt') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path (Join-Path $Temp 'neu') 'frisch.tmp') | Should -BeTrue
            Test-Path -LiteralPath $Temp | Should -BeTrue
        }

        It 'schont frisch entpackte Dateien mit altem Aenderungsdatum (laufende Installer)' {
            $now = Get-Date
            Get-FileStamp ([pscustomobject]@{ CreationTime = $now; LastWriteTime = $now.AddYears(-3) }) | Should -Be $now
            Get-FileStamp ([pscustomobject]@{ CreationTime = $now.AddYears(-3); LastWriteTime = $now }) | Should -Be $now
            if (-not (Test-IsWindowsHost)) { return }   # only Windows keeps a creation time that is independent of the write time
            $f = Join-Path $Temp 'setup-payload.bin'
            Set-Content -LiteralPath $f -Value 'x'
            (Get-Item -LiteralPath $f).LastWriteTime = (Get-Date).AddYears(-3)
            [void](Remove-JunkTree -Path $Temp -MinAgeDays 2)
            Test-Path -LiteralPath $f | Should -BeTrue
        }

        It 'weigert sich, wenn der Ordner selbst eine Verknuepfung ist' {
            $linkRoot = Join-Path (Join-Path $Base 'umgeleitet') 'Temp'
            [void](New-Item -ItemType Directory -Path (Split-Path -Parent $linkRoot) -Force)
            try {
                if (Test-IsWindowsHost) { [void](New-Item -ItemType Junction -Path $linkRoot -Target $Keep -ErrorAction Stop) }
                else { [void](New-Item -ItemType SymbolicLink -Path $linkRoot -Target $Keep -ErrorAction Stop) }
            } catch { Set-ItResult -Skipped -Because 'Verknuepfung konnte nicht angelegt werden'; return }
            (Remove-JunkTree -Path $linkRoot -MinAgeDays 0).Refused | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $Keep 'wichtig.txt') | Should -BeTrue
        }

        It 'loescht in der Simulation nichts' {
            $r = Remove-JunkTree -Path $Temp -MinAgeDays 0 -Simulate
            $r.Deleted | Should -Be 3
            @(Get-ChildItem -LiteralPath $Temp -Recurse -File).Count | Should -Be 3
        }

        It 'weigert sich bei Pfaden, die kein Cache-/Temp-Ort sind' {
            $r = Remove-JunkTree -Path $Keep -MinAgeDays 0
            $r.Refused | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $Keep 'wichtig.txt') | Should -BeTrue
        }

        It 'folgt keinen Verknuepfungen (Junction/Symlink) aus dem Temp-Ordner hinaus' {
            $link = Join-Path $Temp 'link'
            try {
                if (Test-IsWindowsHost) { [void](New-Item -ItemType Junction -Path $link -Target $Keep -ErrorAction Stop) }
                else { [void](New-Item -ItemType SymbolicLink -Path $link -Target $Keep -ErrorAction Stop) }
            } catch { Set-ItResult -Skipped -Because 'Verknuepfung konnte nicht angelegt werden'; return }
            [void](Remove-JunkTree -Path $Temp -MinAgeDays 0)
            Test-Path -LiteralPath (Join-Path $Keep 'wichtig.txt') | Should -BeTrue
        }

        It 'Get-DirStats zaehlt Groesse und Alter korrekt' {
            (Get-DirStats -Path $Temp).Files | Should -Be 3
            (Get-DirStats -Path $Temp -MinAgeDays 2).Files | Should -Be 2
            (Get-DirStats -Path (Join-Path $Base 'gibtesnicht')).Exists | Should -BeFalse
        }
    }
}

Describe 'Diagnose (Rauchtest)' {
    BeforeAll {
        $script:Session = New-TestDir
        $script:Output = & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path $Root 'scripts') 'Invoke-Diagnose.ps1') -Quick -SessionDir $Session 2>&1
    }
    AfterAll { Remove-Item -LiteralPath $Session -Recurse -Force -ErrorAction SilentlyContinue }

    It 'kein Modul bricht ab' {
        ($Output | Out-String) | Should -Not -Match 'FEHLER nach'
    }
    It 'schreibt Befunde, Kennzahlen, Sitzung und Rohdaten aller neun Module' {
        foreach ($f in @('befunde-vorher.json', 'kennzahlen-vorher.json', 'sitzung.json')) { Test-Path -LiteralPath (Join-Path $Session $f) | Should -BeTrue -Because $f }
        @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $Session 'raw') 'vorher') -Filter '*.json').Count | Should -Be 9
    }
    It 'behaelt bei einem Teil-Lauf die Befunde der anderen Module' {
        $path = Join-Path $Session 'befunde-vorher.json'
        $before = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        $otherBefore = @($before.Befunde | Where-Object { $_.Modul -ne 'network' }).Count
        $otherBefore | Should -BeGreaterThan 0
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path $Root 'scripts') 'Invoke-Diagnose.ps1') -Module network -NasTarget 'nas-gibt-es-nicht.invalid' -SessionDir $Session 2>&1 | Out-Null
        $after = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        @($after.Befunde | Where-Object { $_.Modul -ne 'network' }).Count | Should -Be $otherBefore
        @($after.Befunde | Where-Object { $_.Id -eq 'NAS_NAME_UNRESOLVED' }).Count | Should -Be 1
        $after.Anzahl.kritisch | Should -Be @($after.Befunde | Where-Object { $_.Schwere -eq 'kritisch' }).Count
    }

    It 'liefert nur Befunde mit Katalogtext' {
        $b = Get-Content -LiteralPath (Join-Path $Session 'befunde-vorher.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($x in @($b.Befunde)) { $x.Titel | Should -Not -Be $x.Id }
    }
}

Describe 'Aktionen (ohne Aenderung am System)' {
    BeforeAll { $script:Session = New-TestDir }
    AfterAll { Remove-Item -LiteralPath $Session -Recurse -Force -ErrorAction SilentlyContinue }

    It 'Clear-Junk -WhatIf simuliert nur und schreibt kein Aktionsprotokoll' {
        $out = & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Clear-Junk.ps1') -Kategorie standard -WhatIf -SessionDir $Session 2>&1 | Out-String
        $out | Should -Match 'SIMULATION'
        Test-Path -LiteralPath (Join-Path $Session 'aktionen.jsonl') | Should -BeFalse
    }
    It 'Clear-Junk lehnt unbekannte Kategorien ab' {
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Clear-Junk.ps1') -Kategorie dokumente -SessionDir $Session 2>&1 | Out-Null
        $LASTEXITCODE | Should -Be 1
    }
    It 'Set-PerformanceTweak -List zeigt den Katalog' {
        $out = & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Set-PerformanceTweak.ps1') -List 2>&1 | Out-String
        $out | Should -Match 'visuals-performance'
        $out | Should -Match 'Profil Altgeraet'
    }
    It 'Stufe-3-Aktionen werden ohne -Bestaetigt blockiert und protokolliert' {
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Repair-Nas.ps1') -Action EnableSmb1 -SessionDir $Session 2>&1 | Out-Null
        $LASTEXITCODE | Should -Be 2
        $log = @(Read-ActionLog -SessionDir $Session)
        @($log | Where-Object { $_.Status -eq 'blockiert' -and $_.Stufe -eq 3 }).Count | Should -Be 1
    }
    It 'blockierte Aktionen hinterlassen unter -WhatIf keinen Protokolleintrag' {
        $n = @(Read-ActionLog -SessionDir $Session).Count
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Repair-Nas.ps1') -Action AllowInsecureGuest -WhatIf -SessionDir $Session 2>&1 | Out-Null
        @(Read-ActionLog -SessionDir $Session).Count | Should -Be $n
    }
    It 'Add-ActionLog schreibt manuelle Eintraege' {
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'actions') 'Add-ActionLog.ps1') -Aktion 'Luefter gereinigt' -Status durchgefuehrt -Bereich Hardware -SessionDir $Session 2>&1 | Out-Null
        @(Read-ActionLog -SessionDir $Session | Where-Object { $_.Aktion -eq 'Luefter gereinigt' }).Count | Should -Be 1
    }
}

Describe 'Bericht' {
    BeforeAll {
        $script:Session = New-TestDir
        Copy-Item -Path (Join-Path (Join-Path (Join-Path (Join-Path $Root 'tests') 'fixtures') 'sitzung') '*') -Destination $Session -Recurse -Force
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'report') 'New-Report.ps1') -SessionDir $Session 2>&1 | Out-Null
        $script:Draft = Join-Path $Session 'Bericht-Entwurf.md'
    }
    AfterAll { Remove-Item -LiteralPath $Session -Recurse -Force -ErrorAction SilentlyContinue }

    It 'erzeugt den Entwurf mit allen Abschnitten und ohne offene Platzhalter' {
        Test-Path -LiteralPath $Draft | Should -BeTrue
        $text = Get-Content -LiteralPath $Draft -Raw -Encoding UTF8
        $text | Should -Not -Match '\{\{[A-Z_]+\}\}'
        $text | Should -Match 'BUERO-PC-03'
        $text | Should -Match 'Musterpraxis'
        $text | Should -Match '\| behoben \|'
        $text | Should -Match '\| offen \|'
        $text | Should -Match 'McAfee LiveSafe \| blockiert'
        $text | Should -Match '\| 6\.2 \| 41\.7 \|'
        $text | Should -Not -Match 'Diagnose ohne Administratorrechte'
    }
    It 'behaelt Umlaute aus Vorlage, Katalog und Aktionsprotokoll' {
        $text = Get-Content -LiteralPath $Draft -Raw -Encoding UTF8
        $text | Should -Match ('Durchgef' + [char]0xFC + 'hrte Ma' + [char]0xDF + 'nahmen')
        $text | Should -Match ('bis M' + [char]0xE4 + 'rz behalten')
    }
    It 'exportiert nach HTML' {
        Copy-Item -LiteralPath $Draft -Destination (Join-Path $Session 'Bericht.md')
        & $Shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path (Join-Path $Root 'scripts') 'report') 'Export-Report.ps1') -SessionDir $Session 2>&1 | Out-Null
        $html = Get-Content -LiteralPath (Join-Path $Session 'Bericht.html') -Raw -Encoding UTF8
        $html | Should -Match '<h1>PC-Support-Bericht: BUERO-PC-03</h1>'
        $html | Should -Match '<th>Schwere</th>'
        $html | Should -Match '<strong>'
        $html | Should -Not -Match 'CLAUDE:'
        ([regex]::Matches($html, '<table>')).Count | Should -Be ([regex]::Matches($html, '</table>')).Count
    }
}
