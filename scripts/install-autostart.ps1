# Registers the scheduled tasks that keep this machine serving:
#
#   'Guess the Character'          the web app with its tunnel, with a five-minute watchdog that
#                                  also brings it up after a reboot, signed in or not -- see the
#                                  notes below. Its output is data\host-keeper\launcher.log.
#   'Guess the Character (keeper)' scripts/host-keeper.js every two minutes: deploys each merge to
#                                  main once no game is in progress, and restarts a site that is
#                                  running but has stopped answering. Its log is
#                                  data\host-keeper\keeper.log.
#
# To stop this machine hosting, DISABLE 'Guess the Character' (or run -Remove): stopping it is not
# enough, because the watchdog starts it again. The keeper does nothing while that task is
# disabled or missing.
#
# -Remove removes both, and the old "Guess the Character (Discord bot)" task, if a machine still
# has it from before the Discord bot was retired.
#
#   powershell -ExecutionPolicy Bypass -File scripts\install-autostart.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\install-autostart.ps1 -Remove
#   powershell -ExecutionPolicy Bypass -File scripts\install-autostart.ps1 -Interactive
#
# -Interactive registers them the old way, running only while you are signed in (with a console
# window for the launcher). Only for a machine where the default is refused; see "signed in or not".
#
# Safe to re-run with everything up: re-registering a task does not stop a running instance.
#
# Web server AND tunnel in ONE task on purpose. Starting the tunnel on its own -- which is what
# `cloudflared service install` does -- leaves it fronting a dead port whenever the web server
# is not also running, and Cloudflare answers that with a 502 that reads as "the site is broken"
# and sends you debugging the wrong process. start-all already supervises the pair and stops
# them together, so let it own both.
#
# Runs as YOU, not as a service: your user profile (and so ~/.cloudflared/config.yml) is readable
# to your own account and not to LocalSystem -- that is the other half of the same trap.
#
# SIGNED IN OR NOT. Both tasks use an S4U principal ("run whether user is logged on or not", "do
# not store password"): Task Scheduler gets your token when a trigger fires, with nobody signed in.
# That is what the December outage settled -- Windows Update restarted the host at 2:45am, nobody
# signed in for two and a half days, and an Interactive task never fires while nobody is signed in,
# watchdog included. (Pokemondle, on the same machine, stayed up: it is a service.) What S4U costs:
#   - No window. The launcher writes data\host-keeper\launcher.log instead (start-all --log).
#   - No network credentials and no encrypted secrets (DPAPI, so Credential Manager). Nothing here
#     needs them: the repo is public, so the keeper's `git fetch` needs no sign-in (checked with
#     the credential helper switched off), and cloudflared's tunnel credentials are a plain file.
#     A private repo would break deploys, quietly but in keeper.log ("Could not check main").
#   - Your account needs "Log on as a batch job", which Administrators have by default.
# Microsoft documents S4U for your own account as needing no password and no admin prompt; if
# registering is refused here, try an elevated prompt, and failing that -Interactive puts back the
# old behaviour, outage and all.
#
# No at-startup trigger: that one does need elevation, and the five-minute watchdog below already
# fires after a reboot with nobody signed in, so the site is back within five minutes of boot.

param([switch]$Remove, [switch]$Interactive)

$ErrorActionPreference = 'Stop'
$TaskName = 'Guess the Character'
$KeeperTaskName = 'Guess the Character (keeper)'
$BotTaskName = 'Guess the Character (Discord bot)'
$root = Split-Path -Parent $PSScriptRoot

if ($Remove) {
    # Each one only if present: the bot task exists only on machines set up before it was retired.
    foreach ($name in $TaskName, $KeeperTaskName, $BotTaskName) {
        if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $name -Confirm:$false
            "Removed scheduled task '$name'."
        }
    }
    return
}

# "Access is denied" almost always means that task was first registered
# from an elevated prompt, which leaves it owned by Administrators -- updating it then needs
# elevation too, while creating a new task never does.
$failed = @()
function Install-Task([string]$name, [hashtable]$definition) {
    try {
        Register-ScheduledTask -TaskName $name @definition -Force -ErrorAction Stop | Out-Null
        "Registered '$name':"
        (Get-ScheduledTask -TaskName $name).Actions |
            Select-Object Execute, Arguments, WorkingDirectory | Format-List
    } catch {
        Write-Warning "Could not register '$name': $($_.Exception.Message)"
        if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) {
            Write-Warning "  It already exists, probably registered from an elevated prompt. It is unchanged; re-run this from an elevated prompt to update it."
        }
        $script:failed += $name
    }
}

$user = "$env:USERDOMAIN\$env:USERNAME"
$logonType = if ($Interactive) { 'Interactive' } else { 'S4U' }
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType $logonType -RunLevel Limited

$node = (Get-Command node).Source
$action = New-ScheduledTaskAction -Execute $node `
    -Argument 'scripts\start-all.js --secure --tunnel --log' `
    -WorkingDirectory $root
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user

# ExecutionTimeLimit zero means "never time it out": this is a server, not a batch job, and the
# default three-day cap would silently kill it mid-party. RestartCount does NOT cover a crash --
# it only retries a failed launch (tested: a task exiting 1 with RestartCount 3 ran exactly once,
# and a force-killed process came back on the watchdog tick, not a minute later) -- so with only
# the logon trigger, a crash or a kill left the domain dark until the next logon. That is how it
# sat down for a day in September, and twice more in October (the launcher ended with
# 0xC000013A, "closed", overnight, and the site 502'd until someone looked).
#
# So it has a watchdog: a trigger every five minutes that starts it only if it is not
# running (MultipleInstances IgnoreNew -- stated, because a second launcher would fight the first
# for :4180). That only works because start-all now EXITS when the web server or the tunnel dies,
# instead of staying up with the survivor and looking "Running" to this scheduler forever.
#
# One consequence: a launcher started by hand, outside this task, is invisible to it -- the next
# tick starts a second stack that loses the race for :4180. Stop the task, or run the hand-started
# one with this task disabled.
#
# Under S4U this watchdog is also what starts the site after a reboot (see "signed in or not" at
# the top). Before that, the task ran only while someone was signed in, and Windows Update
# restarts left the site dark until someone did: eight hours twice in October, two and a half
# days in December. The logon trigger stays as the quicker start when someone does sign in.
$triggers = @(
    $trigger,
    (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5))
)
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable `
    -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) `
    -MultipleInstances IgnoreNew

Install-Task $TaskName @{
    Action = $action; Trigger = $triggers; Settings = $settings; Principal = $principal
    Description = 'Starts the Guess the Character web server and its named Cloudflare tunnel, signed in or not, and restarts them if they exit.'
}

# The keeper. A short job every two minutes rather than a long-running process, so there is no
# second thing to keep alive: a run that crashes is simply followed by the next one.
#
# Under `conhost --headless` because a console program started by an interactive task opens a
# window, and one flashing up every two minutes on the host's desktop is not acceptable. An S4U
# task has no desktop to open one on, so there it is only kept for -Interactive.
#
# ExecutionTimeLimit covers the slowest run, a deploy with `npm ci` (which host-keeper.js itself
# caps at 15 minutes). IgnoreNew so a slow run is never joined by a second one halfway through a
# deploy. Same principal as the launcher: it runs as you, so git sees your config, and it has to be
# able to stop, start, disable and enable the launcher's task, which is yours.
$keeperAction = New-ScheduledTaskAction -Execute (Join-Path $env:WINDIR 'System32\conhost.exe') `
    -Argument "--headless `"$node`" scripts\host-keeper.js" `
    -WorkingDirectory $root
$keeperTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 2)
$keeperSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20) -StartWhenAvailable `
    -MultipleInstances IgnoreNew

Install-Task $KeeperTaskName @{
    Action = $keeperAction; Trigger = $keeperTrigger; Settings = $keeperSettings; Principal = $principal
    Description = 'Deploys merges to main and restarts the Guess the Character site if it stops answering (scripts/host-keeper.js).'
}

# The keeper deploys only into a checkout that is on main and has no local edits, and says so in
# its log rather than touching anything. Say it here too, since right after installing is when
# someone is looking -- otherwise the first sign is that merges quietly stop arriving.
Push-Location $root
try {
    $branch = (git rev-parse --abbrev-ref HEAD 2>$null)
    $edits = (git status --porcelain --untracked-files=no 2>$null)
    if ($branch -ne 'main') { Write-Warning "This checkout is on '$branch', not main: the keeper will not deploy until it is back on main." }
    if ($edits) {
        Write-Warning 'This checkout has local edits, so the keeper will not deploy until they are committed, stashed or reverted:'
        $edits | ForEach-Object { Write-Warning "  $_" }
    }
} finally { Pop-Location }

if ($failed) { exit 1 }
