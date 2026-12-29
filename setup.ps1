# Install utilities on Windows for development
# Le Tan (tamlokveer at gmail.com)
# https://github.com/tamlok/tnvim

param([string]$Action='', [switch]$Force=$false, [string]$WorkingDirectory='')

# Remove a file if it is a symlink or hardlink (link count > 1), so Copy-Item creates a fresh independent copy
function Remove-If-Link
{
    Param([string]$path)
    if (-Not (Test-Path -Path $path)) { return }
    $item = Get-Item -Path $path -Force
    # Symlink or reparse point
    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        Write-Host "Removing old symlink: $path"
        Remove-Item -Path $path -Force
        return
    }
    # Hardlink: NTFS file with more than 1 link
    if (-Not $item.PSIsContainer) {
        $links = @(fsutil hardlink list $path)
        if ($links.Count -gt 1) {
            Write-Host "Removing old hardlink: $path"
            Remove-Item -Path $path -Force
        }
    }
}

function Setup-Config
{
    # Individual config files - ensure parent directories exist, use $PSScriptRoot for sources
    # Remove old hardlinks/symlinks first so Copy-Item creates independent copies
    Remove-If-Link "$HOME\.wezterm.lua"
    Copy-Item -Force "$PSScriptRoot\wezterm.lua" "$HOME\.wezterm.lua"

    # OMP keeps sessions and settings alongside its tracked configuration.
    $ompFolder = "$HOME\.omp\agent"
    New-Item -ItemType Directory -Force -Path $ompFolder | Out-Null
    Write-Host "Copying config to $ompFolder"
    Copy-Item -Force "$PSScriptRoot\omp\AGENTS.md" $ompFolder
    $ompAgentFolder = "$ompFolder\agents"
    New-Item -ItemType Directory -Force -Path $ompAgentFolder | Out-Null
    Copy-Item -Force "$PSScriptRoot\omp\agents\checkpoint-reviewer.md" $ompAgentFolder
    # Remove the retired continuous-advisor guidance, leaving other OMP state intact.
    if (Test-Path -LiteralPath "$ompFolder\WATCHDOG.md") {
        Remove-Item -LiteralPath "$ompFolder\WATCHDOG.md" -Force -ErrorAction Stop
    }
    Copy-Item -Force "$PSScriptRoot\omp\config.yml" $ompFolder

    # GitHub Copilot CLI: only settings.json is tracked. Do NOT clear this folder -
    # it holds live CLI state (config.json, permissions-config.json, session-state/, logs/).
    $copilotFolder = "$env:USERPROFILE\.copilot"
    New-Item -ItemType Directory -Force -Path $copilotFolder | Out-Null
    Write-Host "Copying config to $copilotFolder"
    Remove-If-Link "$copilotFolder\settings.json"
    Copy-Item -Force "$PSScriptRoot\copilot\settings.json" $copilotFolder

    $herdrFolder = "$env:APPDATA\herdr"
    New-Item -ItemType Directory -Force -Path $herdrFolder | Out-Null
    Remove-If-Link "$herdrFolder\config.toml"
    Copy-Item -Force "$PSScriptRoot\herdr\config.toml" "$herdrFolder\config.toml"

    # Herdr desktop app: only keys.json, settings.json, and shared.json are tracked;
    # layouts, mods, and other runtime state live in the same folder and must not be cleared.
    # Match herdr-app's app_dir() resolution, checking User/Machine env vars too
    # so a fresh Scoop install in this session picks up HERDR_APP_HOME immediately.
    $herdrAppFolder = $env:HERDR_APP_HOME
    if (-Not $herdrAppFolder) {
        $herdrAppFolder = [Environment]::GetEnvironmentVariable("HERDR_APP_HOME", "User")
    }
    if (-Not $herdrAppFolder) {
        $herdrAppFolder = [Environment]::GetEnvironmentVariable("HERDR_APP_HOME", "Machine")
    }
    if (-Not $herdrAppFolder) {
        $xdgConfig = $env:XDG_CONFIG_HOME
        if ($xdgConfig) {
            $herdrAppFolder = Join-Path $xdgConfig "herdr-app"
        } else {
            $herdrAppFolder = Join-Path $HOME ".config\herdr-app"
        }
    }
    New-Item -ItemType Directory -Force -Path $herdrAppFolder | Out-Null
    Initialize-HerdrAppHome -herdrAppFolder $herdrAppFolder
    Write-Host "Copying config to $herdrAppFolder"
    Remove-If-Link "$herdrAppFolder\keys.json"
    Copy-Item -Force "$PSScriptRoot\herdr-app\keys.json" "$herdrAppFolder\keys.json"
    Remove-If-Link "$herdrAppFolder\settings.json"
    Copy-Item -Force "$PSScriptRoot\herdr-app\settings.json" "$herdrAppFolder\settings.json"
    Remove-If-Link "$herdrAppFolder\shared.json"
    Copy-Item -Force "$PSScriptRoot\herdr-app\shared.json" "$herdrAppFolder\shared.json"
    Install-HerdrCoco -herdrAppFolder $herdrAppFolder
}

function Test-HerdrAppBaseline
{
    Param([string]$herdrAppFolder)

    $required = @(
        "mods\sheet-tabs\main.js",
        "mods\sheet-side\main.js",
        "mods\sheet-side\agents.js",
        "layouts\main.json"
    )
    foreach ($rel in $required) {
        if (-Not (Test-Path -LiteralPath (Join-Path $herdrAppFolder $rel))) {
            return $false
        }
    }
    return $true
}

function Initialize-HerdrAppHome
{
    Param([string]$herdrAppFolder)

    if (Test-HerdrAppBaseline -herdrAppFolder $herdrAppFolder) {
        return
    }
    if (-Not (Check-Command-Exists "herdr-app")) {
        return
    }

    Write-Host "Initializing herdr-app workspace in $herdrAppFolder"
    $prevHerdrAppHome = $env:HERDR_APP_HOME
    $proc = $null
    try {
        $env:HERDR_APP_HOME = $herdrAppFolder
        $proc = Start-Process -FilePath "herdr-app" -PassThru
        for ($i = 0; $i -lt 50; $i++) {
            if (Test-HerdrAppBaseline -herdrAppFolder $herdrAppFolder) {
                break
            }
            if ($proc.HasExited) {
                break
            }
            Start-Sleep -Milliseconds 200
        }
    } catch {
        Write-Warning "Failed to launch herdr-app for workspace initialization: $_"
    } finally {
        if ($proc -and (-Not $proc.HasExited)) {
            Start-Process -FilePath "taskkill.exe" -ArgumentList "/PID", $proc.Id, "/T", "/F" -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue
        }
        $env:HERDR_APP_HOME = $prevHerdrAppHome
    }
}

function Install-HerdrCoco
{
    Param([string]$herdrAppFolder)

    foreach ($cmd in @("git", "node", "herdr-app")) {
        if (-Not (Check-Command-Exists $cmd)) {
            Write-Warning "Skipping herdr-coco install: '$cmd' is not on PATH"
            return
        }
    }

    if (-Not (Test-HerdrAppBaseline -herdrAppFolder $herdrAppFolder)) {
        Write-Warning "Skipping herdr-coco install: herdr-app workspace in $herdrAppFolder is not initialized (launch herdr-app once and re-run setup)"
        return
    }

    $repoUrl = "https://github.com/tamlok/herdr-coco.git"
    $cocoDir = Join-Path $env:LOCALAPPDATA "herdr-coco"

    if (Test-Path -LiteralPath (Join-Path $cocoDir ".git")) {
        $origin = (& git -C $cocoDir remote get-url origin 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $origin -notin @($repoUrl, "https://github.com/tamlok/herdr-coco")) {
            Write-Warning "Skipping herdr-coco: $cocoDir origin '$origin' does not match $repoUrl"
            return
        }
        $dirty = (& git -C $cocoDir status --porcelain 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Skipping herdr-coco: could not inspect git status of $cocoDir (exit $LASTEXITCODE)"
            return
        }
        if ($dirty -ne '') {
            Write-Warning "Skipping herdr-coco: $cocoDir has local modifications"
            return
        }
        Write-Host "Upgrading herdr-coco in $cocoDir"
        & git -C $cocoDir pull --ff-only origin HEAD
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "herdr-coco git pull failed (exit $LASTEXITCODE); redeploying existing local checkout"
        }
    } elseif (Test-Path -LiteralPath $cocoDir) {
        Write-Warning "Skipping herdr-coco: $cocoDir exists and is not a git repository"
        return
    } else {
        Write-Host "Cloning herdr-coco into $cocoDir"
        & git clone $repoUrl $cocoDir
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "herdr-coco git clone failed (exit $LASTEXITCODE)"
            return
        }
    }

    $installer = Join-Path $cocoDir "scripts\install.mjs"
    if (-Not (Test-Path -LiteralPath $installer)) {
        Write-Warning "Skipping herdr-coco deploy: missing $installer"
        return
    }

    $prevHerdrAppHome = $env:HERDR_APP_HOME
    try {
        $env:HERDR_APP_HOME = $herdrAppFolder
        # Avoid double quotes in JS so Windows PowerShell 5.1 does not strip them.
        # Persist layout in shared.json (for when Herdr is closed) and attempt a best-effort live switch.
        $deployScript = 'import fs from ''node:fs/promises''; import path from ''node:path''; import { execFileSync } from ''node:child_process''; import { pathToFileURL } from ''node:url''; const home = process.argv[3]; const { deploy } = await import(pathToFileURL(process.argv[2]).href); await deploy({ herdrHome: home, activate: false }); const sp = path.join(home, ''shared.json''); let shared = {}; try { shared = JSON.parse(await fs.readFile(sp, ''utf8'')); } catch (e) { if (e?.code !== ''ENOENT'') throw e; } if (!shared || typeof shared !== ''object'' || Array.isArray(shared)) throw new Error(''shared.json is not a JSON object''); shared.layout = ''main-coco''; await fs.writeFile(sp, JSON.stringify(shared, null, 2) + ''\n'', ''utf8''); try { execFileSync(''herdr-app'', [''do'', ''layout.switch'', JSON.stringify({ name: ''main-coco'' })], { stdio: ''ignore'', timeout: 5000 }); } catch {}'
        & node --input-type=module -e $deployScript -- herdr-coco-deploy $installer $herdrAppFolder
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "herdr-coco deploy failed (exit $LASTEXITCODE)"
            return
        }
        Write-Host "Deployed herdr-coco to $herdrAppFolder"
    } finally {
        $env:HERDR_APP_HOME = $prevHerdrAppHome
    }
}

function Setup-Env
{
    # Default editor for command-line tools
    setx EDITOR "nvim"

    # Add neovim mason bin to user PATH
    $masonBin = "$env:LOCALAPPDATA\nvim-data\mason\bin"
    $currentPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($currentPath -notlike "*$masonBin*") {
        [Environment]::SetEnvironmentVariable("Path", "$masonBin;$currentPath", "User")
    }
}

function Main
{
    Write-Host 'Installing utilities on Windows for development...'

    if ($WorkingDirectory -ne '') {
        Set-Location -Path "$WorkingDirectory"
    }
    if ($Action -eq 'fonts') {
        Check-Admin
        . "$PSScriptRoot\install_font.ps1"
        Install-Fonts -Force
        return
    }

    if ($Action -eq 'config') {
        Setup-Config
        return
    }

    . "$PSScriptRoot\install_font.ps1"

    Install-Fonts

    Refresh-Env

    if (-Not (Check-Command-Exists "scoop")) {
        Write-Host "Installing scoop"
        irm get.scoop.sh | iex

        Refresh-Env
    }

    Ensure-Scoop-Bucket -bucket "extras"
    Ensure-Scoop-Bucket -bucket "versions"

    Check-Admin

    Ensure-Scoop-Shim -shim "scoopcs"

    $newNvim = Scoop-Install -command "nvim" -package "neovim"
    if ($newNvim) {
        Setup-Neovim
    }

    Scoop-Install -command "herdr" -package "herdr"
    Scoop-Install -command "herdr-app" -package "herdr-app"

    # Scoop-Install -command "wezterm" -package "wezterm-nightly"

    Scoop-Install -command "gtags" -package "global"

    Scoop-Install -command "rg" -package "ripgrep"

    Scoop-Install -command "ctags" -package "universal-ctags"

    Scoop-Install -command "sqlite3" -package "sqlite"

    # oh-my-pi coding agent; the `oh-my-pi` manifest in the main bucket ships
    # the `omp` shim, so the command name differs from the package name.
    Scoop-Install -command "omp" -package "oh-my-pi"

    # Don't use Check-Command-Exists for python: Windows ships a Microsoft Store
    # stub `python.exe` that satisfies Get-Command but errors on execution.
    # Actually invoke `python --version` and check the exit code instead.
    $pythonInstalled = $false
    try {
        $null = & python --version 2>&1
        if ($LASTEXITCODE -eq 0) { $pythonInstalled = $true }
    } catch { }
    if (-Not $pythonInstalled) {
        Write-Host "Installing python"
        scoop install python
    } else {
        Write-Host "python already exists"
    }

    $newNvy = Scoop-Install -command "nvy" -package "nvy"
    # Create the launcher whenever it is missing, not only on a fresh install.
    if ($newNvy -or (-Not (Test-Path -Path "C:\Windows\nvyb.cmd"))) {
        $CMD = "start /b nvy"
        $Utf8NoBomEncoding = New-Object System.Text.UTF8Encoding $False
        [System.IO.File]::WriteAllLines("C:\Windows\nvyb.cmd", $CMD, $Utf8NoBomEncoding)
    }

    python3 -m pip install --user --upgrade pynvim

    if (Check-Command-Exists "zellij") {
        Write-Host "zellij already exists"
    } else {
        Write-Host "Installing zellij-nightly"
        scoop bucket add zellij-nightly https://github.com/tamlok/scoop-zellij-nightly
        scoop install zellij-nightly/zellij-nightly
    }

    # winget install Microsoft.Coreutils

    # Node.js/npm for development tools.
    $newNode = Scoop-Install -command "node" -package "nodejs"
    if ($newNode) {
        Refresh-Env
    }

    # Install code graph
    if (-Not (Check-Command-Exists("codegraph"))) {
        irm https://raw.githubusercontent.com/colbymchenry/codegraph/main/install.ps1 | iex
    }

    Setup-Config
    Setup-Env
}

function Is-Admin
{
    $myWindowsID = [System.Security.Principal.WindowsIdentity]::GetCurrent();
    $myWindowsPrincipal = New-Object System.Security.Principal.WindowsPrincipal($myWindowsID);
    $adminRole = [System.Security.Principal.WindowsBuiltInRole]::Administrator;
    return $myWindowsPrincipal.IsInRole($adminRole)
}

function Check-Admin
{
    if (Is-Admin) {
        return
    } else {
        Write-Host "Continue as Administrator"

        $arguments = "-NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        if ($Force) {
            $arguments += ' -Force'
        }
        $arguments += " -WorkingDirectory `"" + (Get-Location).Path + '"'
        if ($Action -ne '') {
            $arguments += " -Action `"$Action`""
        }

        Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments
        exit 0
    }
}

function Install-Fonts
{
    Param([switch]$Force=$false)

    $fontFolder = (Get-Item "$PSScriptRoot\fonts").FullName
    Install-Font "$fontFolder" -Force:$Force
}

function Check-Command-Exists
{
    Param([string]$command)

    if ((Get-Command $command -ErrorAction SilentlyContinue) -eq $null) {
        return $false
    }

    return $true
}

function Ensure-Scoop-Bucket
{
    Param([string]$bucket, [string]$repo = '')

    $buckets = @(scoop bucket list 2>$null | ForEach-Object { $_.Name })
    if ($buckets -contains $bucket) {
        return
    }

    Write-Host "Adding scoop bucket $bucket"
    if ($repo -ne '') {
        scoop bucket add $bucket $repo | Out-Host
    } else {
        scoop bucket add $bucket | Out-Host
    }
}

function Ensure-Scoop-Shim
{
    Param([string]$shim)

    $currentShim = (scoop config shim 2>$null | Out-String).Trim()
    if ($currentShim -eq $shim) {
        return
    }

    # Herdr's Windows foreground CWD tracking skips 32-bit (WOW64) processes,
    # which excludes Scoop's default 32-bit kiennq shim. Use the AnyCPU scoopcs
    # shim so shimmed CLI tools run as 64-bit processes on x64 Windows.
    Write-Host "Configuring scoop shim to $shim"
    scoop config shim $shim | Out-Host
    scoop reset * | Out-Host
}

function Scoop-Install
{
    Param([string]$command, [string]$package)

    if (Check-Command-Exists($command)) {
        Write-Host "$package already exists"
        return $false
    }

    # The app may already be installed while its shim is missing (e.g. a GUI
    # shim exe removed by antivirus). `scoop install` is a no-op in that case,
    # so recreate the shims with `scoop reset` instead. Ask scoop itself whether
    # the app is installed: `scoop prefix` honours configured, portable and
    # global roots, which a hand-rolled path guess would miss.
    $null = scoop prefix $package 2>&1
    $installed = ($LASTEXITCODE -eq 0)

    if ($installed) {
        Write-Host "$package is installed but '$command' is not on PATH; resetting shims"
        scoop reset $package | Out-Host
    } else {
        Write-Host "Installing $package"
        scoop install $package | Out-Host
    }
    $scoopExit = $LASTEXITCODE

    Refresh-Env

    # `scoop` can report per-app failures without a useful exit code, so the
    # real postcondition is that the command is now resolvable.
    if (-Not (Check-Command-Exists($command))) {
        throw "Failed to make '$command' available via scoop package '$package' (scoop exit code $scoopExit)"
    }

    return $true
}

function Refresh-Env
{
    # Pick up User/Machine PATH entries registered after this process started
    # (e.g. a fresh scoop shims directory) while keeping process-only entries
    # and their precedence.
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $merged = New-Object 'System.Collections.Generic.List[string]'
    $sources = @($Env:Path)
    foreach ($scope in @("Machine", "User")) {
        $sources += ,([System.Environment]::GetEnvironmentVariable("Path", $scope))
    }
    foreach ($source in $sources) {
        if (-Not $source) { continue }
        foreach ($part in ($source -split ';')) {
            if ($part -eq '') { continue }
            # Deduplicate on a normalized key, but keep the entry verbatim:
            # trimming a trailing backslash would turn the root `C:\` into the
            # drive-relative `C:`.
            $key = $part
            if ($key -ne [System.IO.Path]::GetPathRoot($key)) { $key = $key.TrimEnd('\') }
            if ($seen.Add($key)) { $merged.Add($part) }
        }
    }
    $Env:Path = ($merged -join ';')
}

function Setup-Neovim
{
    Write-Host "Setup NeoVim"
    Refresh-Env
    $nvim = Get-Command 'nvim' -ErrorAction SilentlyContinue
    if ($nvim -eq $null) {
        Write-Host "Failed to locate NeoVim"
        return
    }

    $nvimFolder = (Get-Item $nvim.Path).Directory.FullName
    Write-Host "NeoVim folder: $nvimFolder"

    Add-Neovim-To-Context-Menu $nvimFolder
}

function Add-Neovim-To-Context-Menu
{
    Param([string]$nvimFolder)

    $neovimKeyStr = 'Registry::HKEY_CLASSES_ROOT\*\shell\Neovim'
    if ((Get-Item -LiteralPath "$neovimKeyStr") -eq $null) {
        Write-Host "Create registry key $neovimKeyStr"
        New-Item "$neovimKeyStr" > $null
    }

    $displayName = 'Edit with Neovim'
    Set-ItemProperty -LiteralPath "$neovimKeyStr" -Name '(Default)' -Value "$displayName"
    $icon = "`"$nvimFolder\bin\nvim-qt.exe`""
    Set-ItemProperty -LiteralPath "$neovimKeyStr" -Name 'Icon' -Value "$icon"

    $commandKeyStr = "$neovimKeyStr\command"
    if ((Get-Item -LiteralPath "$commandKeyStr") -eq $null) {
        Write-Host "Create registry key $commandKeyStr"
        New-Item "$commandKeyStr" > $null
    }

    $command = "`"$nvimFolder\bin\nvim-qt.exe`" `"%1`""
    Set-ItemProperty -LiteralPath "$commandKeyStr" -Name '(Default)' -Value "$command"
}

Main
