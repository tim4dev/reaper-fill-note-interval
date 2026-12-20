-- @description Fill note interval
-- @version 1.0
-- @about Insert evenly spaced MIDI notes between two selected notes.

local reaper = reaper
local action_name = "Fill note interval"
local tolerance = 1e-7

local function show_message(message)
  reaper.ShowMessageBox(message, action_name, 0)
end

local function read_note(take, index)
  local ok, _, muted, start_ppq, end_ppq, channel, pitch, velocity =
    reaper.MIDI_GetNote(take, index)
  if ok then
    return {
      start_ppq = start_ppq,
      end_ppq = end_ppq,
      channel = channel,
      pitch = pitch,
      velocity = velocity,
      muted = muted,
    }
  end
end

local function repeats_source(take, item, item_end)
  if reaper.GetMediaItemInfo_Value(item, "B_LOOPSRC") == 0 then
    return false
  end

  local source = reaper.GetMediaItemTake_Source(take)
  local source_length, length_is_qn = reaper.GetMediaSourceLength(source)
  local playrate = reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
  local source_offset
  if length_is_qn then
    local source_start_qn = reaper.MIDI_GetProjQNFromPPQPos(take, 0)
    source_offset = reaper.TimeMap2_timeToQN(0, item_end) - source_start_qn
  else
    source_offset = item_end - reaper.MIDI_GetProjTimeFromPPQPos(take, 0)
  end
  return source_offset * playrate > source_length + tolerance
end

local function fill_note_interval()
  local editor = reaper.MIDIEditor_GetActive()
  local take = editor and reaper.MIDIEditor_GetTake(editor)
  if not take or not reaper.TakeIsMIDI(take) then
    return show_message("Open a MIDI item in the MIDI editor.")
  end

  local first_index = reaper.MIDI_EnumSelNotes(take, -1)
  local last_index = first_index >= 0 and reaper.MIDI_EnumSelNotes(take, first_index) or -1
  if last_index < 0 or reaper.MIDI_EnumSelNotes(take, last_index) >= 0 then
    return show_message("Select exactly two notes in the active MIDI take.")
  end

  local first = read_note(take, first_index)
  local last = read_note(take, last_index)
  if not first or not last then
    return show_message("Could not read the selected notes.")
  end
  if first.start_ppq > last.start_ppq then
    first, last = last, first
  end
  if first.pitch ~= last.pitch or first.channel ~= last.channel
    or first.start_ppq == last.start_ppq then
    return show_message("Select two notes of the same pitch and MIDI channel with different starts.")
  end

  local item = reaper.GetMediaItemTake_Item(take)
  local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  if repeats_source(take, item, item_end) then
    return show_message("Use Glue items to expand the loop before filling the interval.")
  end
  if reaper.MIDI_GetProjTimeFromPPQPos(take, first.start_ppq) < item_start - tolerance
    or reaper.MIDI_GetProjTimeFromPPQPos(take, last.start_ppq) >= item_end then
    return show_message("Both note starts must be inside the active MIDI item.")
  end

  local accepted, input = reaper.GetUserInputs(action_name, 1, "Total notes (including both ends):", "5")
  if not accepted then
    return
  end
  local total_notes = tonumber(input:match("^%s*(%d+)%s*$"))
  if not total_notes or total_notes < 2 then
    return show_message("Enter a whole number of 2 or greater.")
  end
  if total_notes == 2 then
    return
  end

  local duration = first.end_ppq - first.start_ppq
  local intervals = total_notes - 1
  local span = last.start_ppq - first.start_ppq
  if intervals > span then
    return show_message("There are too few MIDI ticks for this many notes.")
  end

  local function position_at(index)
    return math.floor(first.start_ppq + span * (index / intervals) + 0.5)
  end

  local first_new_start = position_at(1)
  local _, note_count = reaper.MIDI_CountEvts(take)
  for index = 0, note_count - 1 do
    local existing = read_note(take, index)
    if existing and existing.pitch == first.pitch and existing.channel == first.channel then
      if existing.start_ppq > first.start_ppq and existing.start_ppq < last.start_ppq then
        return show_message("The interval already contains a note of the same pitch and channel.")
      end
      if existing.start_ppq <= first.start_ppq and existing.end_ppq > first_new_start then
        return show_message("A new note would overlap an existing note of the same pitch and channel.")
      end
    end
  end

  local saved, original_events = reaper.MIDI_GetAllEvts(take)
  if not saved then
    return show_message("Could not read the original MIDI events.")
  end

  for index = 1, intervals - 1 do
    local start_ppq = position_at(index)
    local end_ppq = math.min(start_ppq + duration, position_at(index + 1))
    local inserted = reaper.MIDI_InsertNote(
      take, true, first.muted, start_ppq, end_ppq, first.channel, first.pitch, first.velocity, true
    )
    if not inserted then
      reaper.MIDI_SetAllEvts(take, original_events)
      reaper.UpdateItemInProject(item)
      return show_message("Could not insert the new notes.")
    end
  end
  reaper.MIDI_Sort(take)
  reaper.UpdateItemInProject(item)
  reaper.Undo_OnStateChange_Item(0, action_name, item)
end

reaper.defer(function() end) -- Create an undo point only after inserting notes.
fill_note_interval()
