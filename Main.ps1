using namespace System.Collections.Generic

<#
Sorry for making this so complicated... I should've just written this in C#, but powershell allows for easy editing

This is the main script of several. This one handles the graphical interface for our application.

First thing that makes this complicated, WPF:
    WPF is the graphical Interface that Windows applications developed in C# used to run. Many still do, but Microsoft wants developers to use UWP or MAOI instead, which are similar but designed for AppX interfaces.
    Powershell can use anything C# can, sort of, but it's not recommended. Still, powershell is easy to edit and troublsehoot, so that's why I stuck with it

Second, Multithreading:
    Due to heavy jobs like syncing AD grops, the GUI will freeze unless we use multithreading. Multithreading makes everything a lot more complicated though.
    The GUI is run in a background process, that we will send changes to, to avoid freezing.
    Heavy operations will be done in the main thread (this window).
#>

# Makes null references not allowed. Good for debugging
Set-StrictMode -Version 3.0

# ================================================================================================================================
# Classes 
# ================================================================================================================================

<#
.SYNOPSIS
    Converted from AD group to a lighter version for our needs. Also allows us to easily navigate between children and parents
#>


# ================================================================================================================================
# Script Variables 
# ================================================================================================================================

$RunspaceName = "EduWin Manager - $($env:USERNAME)"

# This hashtable will include all shared variables between our GUI and main thread
# This means it's modified by both this script, and MainWindow.ps1
$Synced = [hashtable]::Synchronized(@{
    path = ""                       # The working path of this script, or the parent path
    Gui = $null                     # Reference to the Main Window GUI
    Dispatcher = $null              # The dispatcher that handles working in two different threads

    Ready = $false                  # Will be set to true once the GUI is fully loaded
    Exiting = $false                # True when closing/closed window
    Progress = 0                    # For the progress bar. 0 - 100
    Mode = ""                       # What to display. Default mode is browsing per group
    QueuedEvent = ""                # The event that will be pushed from the GUI, to the main thread

    SelectedGroup = $null           # The selected group in the gui
    CommitedChanges = @{}           # Once a change has been sent to the main thread

    RootGroup = $null              # Edu Windows - All
    GroupsDictionary = @{}         # A dictionary containing all groups
})


# ================================================================================================================================
# GUI Functions
# ================================================================================================================================

<#
.SYNOPSIS
    Helper function for updating the GUI
#>
function Invoke-Gui {
    param (
        [scriptblock] $ScriptBLock,
        [switch] $Sync
    )

    # Don't push gui changes if GUI is not ready
    if(-not $Synced.Ready) {
        return
    }

    # Don't invoke new changes when Window is closing
    if($Synced.Exiting) {
        return
    }
    
    $Synced.Dispatcher.Invoke(
        [System.Windows.Threading.DispatcherPriority]::Normal,
        [Action] $ScriptBLock
    )
}

function Set-StatusText {
    param (
        [string] $text
    )

    Write-Host "Set-StatusText"
    Invoke-Gui {
        $Synced.Gui.StatusTextBlock.Text = $text
    }
}

<#
.SYNOPSIS
    Disables buttons so user can't make any changes while a process is loading
#>
function Disable-GuiInput {
    Write-Host "Disable-GuiInput"
    Invoke-Gui {
        $Synced.Gui.BrowserTreeView.IsEnabled = $false
        $Synced.Gui.BrowseByGroupsRadioButton.IsEnabled = $false
        $Synced.Gui.BrowseByApplicationRadioButton.IsEnabled = $false
        $Synced.Gui.RefreshDetailsButton.IsEnabled = $false
        $Synced.Gui.MemberOfApplicationsListBox.IsEnabled = $false
        $Synced.Gui.AddApplicationsButton.IsEnabled = $false
        
        $Synced.RemoveSelectedApplicationsButton.IsEnabled = $false
        $Synced.RemoveSelectedApplicationsButton.IsEnabled = $false
        $Synced.RemoveAllApplicationsButton.IsEnabled = $false
        $Synced.RevertChangesApplicationsButton.IsEnabled = $false
        $Synced.SaveChangedApplicationsButton.IsEnabled = $false
    }
}

<#
.SYNOPSIS
    Enables buttons again
#>
function Enable-GuiInput {
    Write-Host "Enable-GuiInput"
    Invoke-Gui {
        $Synced.Gui.BrowserTreeView.IsEnabled = $true
        $Synced.Gui.BrowseByGroupsRadioButton.IsEnabled = $true
        $Synced.Gui.BrowseByApplicationRadioButton.IsEnabled = $true
        $Synced.Gui.RefreshDetailsButton.IsEnabled = $true
        $Synced.Gui.MemberOfApplicationsListBox.IsEnabled = $true
        $Synced.Gui.AddApplicationsButton.IsEnabled = $true

        $Synced.RemoveSelectedApplicationsButton.IsEnabled = $true
        $Synced.RemoveSelectedApplicationsButton.IsEnabled = $true
        $Synced.RemoveAllApplicationsButton.IsEnabled = $true
        $Synced.RevertChangesApplicationsButton.IsEnabled = $true
        $Synced.SaveChangedApplicationsButton.IsEnabled = $true
    }
}



# ================================================================================================================================
# Start new thread/runspace with graphical interface 
# ================================================================================================================================

# Start with disposing previous sessions if found:
Get-runspace -Name $RunspaceName | ForEach-Object { $_.Dispose() }

# Create new runspace
$guiRunspace = [runspacefactory]::CreateRunspace()
$guiRunspace.ApartmentState = [System.Threading.ApartmentState]::STA
$guiRunspace.ThreadOptions  = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
$guiRunspace.Name = $RunspaceName
$guiRunspace.Open()

# Inject shared state into the runspace so the script body can reach it
$guiRunspace.SessionStateProxy.SetVariable('Synced', $Synced)

$guiPipeline = [PowerShell]::Create()
$guiPipeline.Runspace = $guiRunspace

# Run mainwindow.ps1, which returns a scriptblock. BeginInvoke() runs the scriptblock
$guiScriptBlock = . "$($Synced.path).ps1"
$guiPipeline.AddScript($guiScriptBlock) | Out-Null
$guiHandle = $guiPipeline.BeginInvoke()

# Wait for graphical interface to load (usually requires just half a second)
$timedOut = $true
foreach($i in 1..120) {
    Start-Sleep -Milliseconds 500

    # Ready is set to true once the window is fully loaded. See MainWindow.ps1
    if($Synced.Ready -eq $true) {
        $timedOut = $false
        break
    }
    Write-Host "Waiting for window to load..."
}
if($timedOut) {
    Write-Error "Loading the window timed out!"
    $guiPipeline.EndInvoke($guiHandle)
    $guiPipeline.Dispose()
    $guiRunspace.Close()
    $guiRunspace.Dispose()

    exit 1
}


# ================================================================================================================================
# Main loop
# ================================================================================================================================


$running = $true
while($running) {
    # Check if any event has fired
    switch($Synced.QueuedEvent) {
        $null {
            # No event queued.
            break
        }
        "Application Started" {
            Write-Host "Event: Application Started"
        }
        "Application Closed" {
            Write-Host "Event: Application Closed"
            $running = $false
        }
        "Switch Browse Mode" {
            Write-Host "Event: Switch Browse Mode"
        }
        "Refresh Details" {
            Write-Host "Event: Refresh Details"
        }
        "Selection Changed" {
            Write-Host "Event: Selection Changed"
        }
        default {
            # Event does not match any of our checks.
            Write-Error "'$($Synced.QueuedEvent)' does not match any registered events"
        }
    }

    $Synced.QueuedEvent = $null
    Start-Sleep -Milliseconds 100
}

# Cleanup
$guiPipeline.EndInvoke($guiHandle)
$guiPipeline.Dispose()
$guiRunspace.Close()
$guiRunspace.Dispose()
