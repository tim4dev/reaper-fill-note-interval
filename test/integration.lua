-- Run as a ReaScript. The new unsaved tab is left open for inspection.
local r = reaper
local dir = debug.getinfo(1, "S").source:match("^@(.+[/\\])")
local log = assert(io.open(dir .. "integration.log", "w"))
local original = r.EnumProjects(-1)
local project, item, take, empty
local passed, failed = 0, 0

local function events()
  local ok, data = r.MIDI_GetAllEvts(take)
  assert(ok)
  return data
end

local function insert(start, finish, selected, channel, pitch)
  assert(r.MIDI_InsertNote(take, selected ~= false, true, start, finish,
    channel or 3, pitch or 36, 91, true))
end

local function run(input, warning)
  assert(r.EnumProjects(-1) == project)
  local editor = assert(r.MIDIEditor_GetActive(), "No active MIDI editor")
  assert(r.MIDIEditor_GetTake(editor) == take, "Unexpected active take")
  local message
  local api = setmetatable({
    GetUserInputs = function() return input ~= false, input end,
    ShowMessageBox = function(text) message = text end,
  }, {__index = r})
  local env = setmetatable({reaper = api}, {__index = _G})
  assert(loadfile(dir .. "../FillNoteInterval.lua", "t", env))()
  assert(warning and message and message:find(warning, 1, true)
    or not warning and not message, message or "Expected " .. tostring(warning))
end

local function test(name, body)
  local ok, err = xpcall(function()
    assert(r.MIDI_SetAllEvts(take, empty))
    insert(100, 103)
    assert(r.MIDI_InsertNote(take, true, false, 110, 117, 3, 36, 64, true))
    r.MIDI_Sort(take)
    body()
  end, debug.traceback)
  if ok then
    passed = passed + 1
    log:write("PASS ", name, "\n")
  else
    failed = failed + 1
    log:write("FAIL ", name, "\n", err, "\n")
  end
end

local function unchanged(input, warning)
  local before = events()
  run(input, warning)
  assert(events() == before, "MIDI events changed")
end

local function suite()
  r.Main_OnCommand(41929, 0) -- New project tab (ignore default template)
  project = assert(r.EnumProjects(-1))
  assert(project ~= original and r.CountTracks(project) == 0, "Expected a new empty tab")
  r.InsertTrackAtIndex(0, false)
  local track = assert(r.GetTrack(project, 0))
  item = assert(r.CreateNewMIDIItemInProj(track, 4, 12, true))
  take = assert(r.GetActiveTake(item))
  empty = events()
  r.SetMediaItemSelected(item, true)
  r.Main_OnCommand(40153, 0) -- Open selected item in MIDI editor

  test("cancel", function() unchanged(false) end)
  test("two endpoints", function() unchanged("2") end)
  test("invalid input", function() unchanged("3.5", "whole number") end)
  test("insufficient ticks", function() unchanged("12", "too few") end)
  test("overlap", function() unchanged("7", "overlap") end)
  test("occupied interval", function()
    insert(104, 105, false)
    r.MIDI_Sort(take)
    unchanged("3", "already contains")
  end)
  test("third selected note", function()
    insert(104, 105, true, 4)
    r.MIDI_Sort(take)
    unchanged("3", "exactly two")
  end)
  test("other channel and pitch", function()
    insert(104, 108, false, 4)
    insert(106, 109, false, 3, 37)
    r.MIDI_Sort(take)
    local before = events()
    run("3")
    local _, count = r.MIDI_CountEvts(take)
    assert(count == 5)
    assert(r.MIDI_DeleteNote(take, 2))
    assert(events() == before)
  end)
  test("visible loop", function()
    local length = r.GetMediaItemInfo_Value(item, "D_LENGTH")
    local loop = r.GetMediaItemInfo_Value(item, "B_LOOPSRC")
    r.SetMediaItemInfo_Value(item, "B_LOOPSRC", 1)
    r.SetMediaItemInfo_Value(item, "D_LENGTH", length * 2)
    local ok, err = pcall(unchanged, "3", "Glue items")
    r.SetMediaItemInfo_Value(item, "D_LENGTH", length)
    r.SetMediaItemInfo_Value(item, "B_LOOPSRC", loop)
    assert(ok, err)
  end)
  test("rounding, duration, selection and attributes", function()
    run("5")
    local _, count = r.MIDI_CountEvts(take)
    assert(count == 5, count)
    local starts = {100, 103, 105, 108, 110}
    for i, start in ipairs(starts) do
      local ok, selected, muted, pos, stop, channel, pitch, velocity = r.MIDI_GetNote(take, i - 1)
      assert(ok and selected and muted == (i < 5) and pos == start
        and stop == (starts[i + 1] or 117) and channel == 3 and pitch == 36
        and velocity == (i == 5 and 64 or 91), "Unexpected note " .. i)
    end
  end)
  test("one undo restores original events", function()
    r.UpdateItemInProject(item)
    r.Undo_OnStateChangeEx2(project, "Test fixture", -1, -1)
    local before = events()
    run("3")
    assert(events() ~= before)
    assert(r.Undo_CanUndo2(project) == "Fill note interval")
    r.Undo_DoUndo2(project)
    take = assert(r.GetActiveTake(r.GetMediaItem(project, 0)))
    assert(events() == before, "Undo did not restore MIDI")
  end)
end

r.defer(function() end)
log:write("REAPER ", r.GetAppVersion(), "\n")
local ok, err = xpcall(suite, debug.traceback)
if not ok then
  failed = failed + 1
  log:write(err, "\n")
end
if project and project ~= original then r.SelectProjectInstance(original) end
log:write(("%d passed, %d failed\n"):format(passed, failed))
log:close()
