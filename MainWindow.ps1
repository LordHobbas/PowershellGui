$GuiScriptBlock = {
    $timer = [System.Windows.Threading.DispatcherTimer]::new()

    # Add needed assemblies for WPF to work
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase

    # Read the xaml file
    $xaml = Get-Content "$($Synced.path)\MainWindow.xaml"
    $reader = [System.Xml.XmlNodeReader]::new([xml]$xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)

    # ================================================================
    # Load controls, and sync to main thread
    # ================================================================

    # Store all controls under one hashtable named GUI. This makes it easier to sync between threads
    $Gui = @{
        Window                              = $Window
        StatusTextBlock                     = $Window.FindName("StatusTextBlock")
        StatusProgressBar                   = $Window.FindName("StatusProgressBar")

        BrowserTreeView                     = $Window.FindName("BrowserTreeView")
        BrowserSearchBox                    = $Window.FindName("BrowserSearchBox")
        BrowserDefaultText                  = $Window.FindName("BrowserDefaultText")
        BrowseByGroupsRadioButton           = $Window.FindName("BrowseByGroupsRadioButton")
        BrowseByApplicationRadioButton      = $Window.FindName("BrowseByApplicationRadioButton")

        RefreshDetailsButton                = $Window.FindName("RefreshDetailsButton")

        ApplicationsFilterBox               = $Window.FindName("ApplicationsFilterBox")
        ApplicationsFilterDefaultText       = $Window.FindName("ApplicationsFilterDefaultText")
        MemberOfApplicationsListBox         = $Window.FindName("MemberOfApplicationsListBox")

        AddApplicationsButton               = $Window.FindName("AddApplicationsButton")
        RemoveSelectedApplicationsButton    = $Window.FindName("RemoveSelectedApplicationsButton")
        RemoveAllApplicationsButton         = $Window.FindName("RemoveAllApplicationsButton")
        RevertChangesApplicationsButton     = $Window.FindName("RevertChangesApplicationsButton")
        SaveChangedApplicationsButton       = $Window.FindName("SaveChangedApplicationsButton")
    }

    # Now sync the variables
    $Synced.Gui = $Gui
    $Synced.Dispatcher = $window.Dispatcher
    $Synced.Mode = "Browse By Groups"
    $Synced.Progress = 0
    $Synced.Ready = $false


    # ================================================================
    # Events
    # ================================================================

    $UpdateProgress = {
        $Gui.StatusProgressBar.value = $Synced.Progress
    }

    $Window.Add_Loaded({
        # Signal the main thread
        $Synced.Ready = $true
        $Synced.QueuedEvent = "Application Started"
        $Synced.Exiting = $false

        # Start timer
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [TimeSpan]"0:0:0.20"
        $timer.Add_Tick($UpdateProgress)
        $timer.Start()
    })

    $window.Add_Closed({
        $timer.Stop()
        $synced.ready = $false
        $Synced.QueuedEvent = "Application Closed"
        $Synced.Exiting = $true
    })

    # Filter text boxes
    $Gui.ApplicationsFilterBox.Add_TextChanged({
        if($Gui.ApplicationsFilterBox.Text -ne "") {
            $Gui.ApplicationsFilterDefaultText.Visibility = "Collapsed"
        } else {
            $Gui.ApplicationsFilterDefaultText.Visibility = "Visible"
        }
    })

    $Gui.BrowserSearchBox.Add_TextChanged({
        if($Gui.BrowserSearchBox.Text -ne "") {
            $Gui.BrowserDefaultText.Visibility = "Collapsed"
        } else {
            $Gui.BrowserDefaultText.Visibility = "Visible"
        }
    })

    # Refresh Details
    $Gui.RefreshDetailsButton.Add_Click({
        $Synced.QueuedEvent = "Refresh Details"
    })

    #Switch between modes
    $Gui.BrowseByGroupsRadioButton.Add_Checked({ 
        $Synced.Mode = "Browse By Groups"
        $Synced.QueuedEvent = "Switch Browse Mode"
    })

    $Gui.BrowseByApplicationRadioButton.Add_Checked({ 
        $Synced.Mode = "Browse By Applications"
        $Synced.QueuedEvent = "Switch Browse Mode"
    })

    # Browser tree selection
    $Gui.BrowserTreeView.Add_SelectedItemChanged({
        $Synced.QueuedEvent = "Selection Changed"
        $Synced.SelectedGroup = $Gui.BrowserTreeView.SelectedItem.Tag
    })


    # ================================================================
    # Register as ready, and show dialog
    # ================================================================

    [void] $window.ShowDialog()
}
return $GuiScriptBlock
