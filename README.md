# Fill Note Interval for REAPER 7

Fill Note Interval inserts evenly spaced MIDI notes between two selected notes, even when the spacing doesn't line up with the grid. For example, select two kick hits and enter `5`. The script keeps both hits in place and adds three kicks between them, for a total of five.

Requires REAPER 7. SWS and ReaPack are optional.

## Manual installation from GitHub

1. Open the [GitHub repository](https://github.com/tim4dev/reaper-fill-note-interval), choose **Code → Download ZIP**, and extract the archive. Locate `FillNoteInterval.lua` in the extracted folder.
2. In REAPER's main window, choose **Options → Show REAPER resource path in explorer/finder**. Copy the file to the `Scripts` folder at that location. Create the folder if needed.
3. Double-click any MIDI item to open the MIDI editor. Choose **Actions → Show action list**. In the **Section** field, select **MIDI Editor**.
4. Click **New action → Load ReaScript**, select `FillNoteInterval.lua`, and click **Open**.
5. Search for `FillNoteInterval` in the action list. Click **Run** to launch it, or click **Add** under **Shortcuts for selected action** to assign a keyboard shortcut.

## Usage

1. Open a MIDI item and select exactly two notes of the same pitch and MIDI channel. Their start positions must differ. If the item contains visible loop repetitions, select it in the main window and run **Glue items** first.
2. Run the action and enter the **total number of notes, including both endpoints**. Entering `2` leaves the item as it is.
3. Click **OK**. The inserted notes are selected along with the two endpoints. One **Undo** reverts the insertion.

Spacing is measured in MIDI ticks between the start positions of the two selected notes. Fractional positions are rounded to the nearest tick. The added notes inherit pitch, channel, velocity, mute state, and duration from the earlier note. If the duration exceeds the available space, the script shortens only the inserted note so it ends at the next note's start.

The script makes no changes if a note of the same pitch and MIDI channel is already between the endpoints, or if an inserted note would overlap an existing note of that pitch and channel.

Also available on [REAPER Stash](https://stash.reaper.fm/v/53595/FillNoteInterval-1.zip).
