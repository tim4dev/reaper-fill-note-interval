-- Run with lua test/run.lua or as a ReaScript. No project is modified.
local dir = debug.getinfo(1, "S").source:match("^@(.+[/\\])") or "./"
local passed, failed = 0, 0
local log = {}

-- MIDI_GetNote fields after the success flag, in API order.
local function note(start, finish, selected, channel, pitch)
  return {selected ~= false, true, start, finish, channel or 3, pitch or 36, 91}
end

local function snapshot(notes)
  local rows = {}
  for i, n in ipairs(notes) do
    local fields = {}
    for j, value in ipairs(n) do fields[j] = tostring(value) end
    rows[i] = table.concat(fields, ",")
  end
  return table.concat(rows, "\n")
end

local function check(name, options, expected, message)
  local first = note(10, options.finish or 12)
  local last = {true, false, options.last or 20, 24, 3, 36, 64}
  local notes = options.notes or {first, last}
  local before, original_count = snapshot(notes), #notes
  local undo, attempts = 0, 0
  local error_text
  local api = {
    defer = function() end,
    MIDIEditor_GetActive = function() return not options.closed end,
    MIDIEditor_GetTake = function() return notes end,
    TakeIsMIDI = function() return true end,
    MIDI_EnumSelNotes = function(_, index)
      for i = index + 2, #notes do
        if notes[i][1] then return i - 1 end
      end
      return -1
    end,
    MIDI_GetNote = function(_, index) return true, table.unpack(notes[index + 1]) end,
    GetMediaItemTake_Item = function() return 1 end,
    GetMediaItemInfo_Value = function(_, key)
      return ({D_POSITION = 0, D_LENGTH = options.length or 100, B_LOOPSRC = 1})[key]
    end,
    GetMediaItemTake_Source = function() return 1 end,
    GetMediaSourceLength = function() return 100, true end,
    GetMediaItemTakeInfo_Value = function() return 1 end,
    MIDI_GetProjQNFromPPQPos = function(_, tick) return tick end,
    MIDI_GetProjTimeFromPPQPos = function(_, tick) return tick end,
    TimeMap2_timeToQN = function(_, time) return time end,
    GetUserInputs = function() return not options.cancel, options.input or "5" end,
    ShowMessageBox = function(text) error_text = text end,
    MIDI_CountEvts = function() return true, #notes end,
    MIDI_GetAllEvts = function() return true, {table.unpack(notes)} end,
    MIDI_SetAllEvts = function(_, saved) notes = saved return true end,
    MIDI_InsertNote = function(_, ...)
      attempts = attempts + 1
      if attempts == options.fail_at then return false end
      notes[#notes + 1] = {table.unpack({...}, 1, 7)}
      return true
    end,
    MIDI_Sort = function()
      table.sort(notes, function(a, b) return a[3] < b[3] end)
    end,
    UpdateItemInProject = function() end,
    Undo_OnStateChange_Item = function() undo = undo + 1 end,
  }

  local ok, err = pcall(function()
    local env = setmetatable({reaper = api}, {__index = _G})
    assert(loadfile(dir .. "../FillNoteInterval.lua", "t", env))()
    assert(message and error_text and error_text:find(message, 1, true)
      or not message and not error_text, "unexpected message: " .. tostring(error_text))
    assert(undo == (expected and 1 or 0), "undo points: " .. undo)
    assert(attempts == (options.fail_at or (expected and #expected - original_count or 0)),
      "unexpected insertion attempts")
    local wanted = expected and snapshot(expected) or before
    assert(snapshot(notes) == wanted, "expected:\n" .. wanted .. "\ngot:\n" .. snapshot(notes))
  end)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    log[#log + 1] = name .. ": " .. tostring(err)
  end
end

local a, b = note(10, 12), {true, false, 20, 24, 3, 36, 64}
check("round half ticks and copy earlier note", {input = " 5 "},
  {a, note(13, 15), note(15, 17), note(18, 20), b})
check("shorten only inserted notes", {finish = 13},
  {note(10, 13), note(13, 15), note(15, 18), note(18, 20), b})
check("one tick per interval", {input = "4", finish = 11, last = 13},
  {note(10, 11), note(11, 12), note(12, 13), {true, false, 13, 24, 3, 36, 64}})
local other = note(14, 19, false, 4)
local higher = note(16, 18, false, 3, 37)
check("ignore unrelated notes", {notes = {a, other, higher, b}, input = "3"},
  {a, other, note(15, 17), higher, b})

check("closed editor", {closed = true}, nil, "Open a MIDI item")
for _, notes in ipairs({{}, {a}, {a, note(14, 15), b}}) do
  check("selection of " .. #notes, {notes = notes}, nil, "exactly two")
end
check("pitch", {notes = {a, note(20, 24, true, 3, 37)}}, nil, "same pitch")
check("channel", {notes = {a, note(20, 24, true, 4)}}, nil, "same pitch")
check("same start", {last = 10}, nil, "different starts")
check("loop repetition", {length = 101}, nil, "Glue items")
check("end is exclusive", {length = 20}, nil, "inside")
check("cancel", {cancel = true})
check("two endpoints", {input = "2"})
for _, input in ipairs({"", "1", "-3", "2.5", "5x"}) do
  check("invalid input " .. input, {input = input}, nil, "whole number")
end
check("too dense", {input = "12"}, nil, "too few MIDI ticks")
check("occupied", {notes = {a, note(14, 15, false), b}}, nil, "already contains")
check("overlap", {finish = 14}, nil, "overlap")
check("rollback after partial insertion", {fail_at = 2}, nil, "Could not insert")

log[#log + 1] = ("%d passed, %d failed"):format(passed, failed)
local report = table.concat(log, "\n") .. "\n"
if reaper then
  reaper.ShowConsoleMsg(report)
else
  io.write(report)
  if failed > 0 then os.exit(1) end
end
