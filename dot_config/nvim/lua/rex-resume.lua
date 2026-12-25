-- [[ Rex resume ]]
--  Saves a session per Neovim instance and tells Rex how to reopen it (`nvim -S <session>`)
--  after a Rex restart or reboot. No-op outside of Rex.
--  The matching trust rules live in `~/.config/rex/init.lua`.
--  See https://www.superlogical.com/rex/docs/customize/resume-rules

local token = vim.env.OSC7577_TOKEN
if not token then
  return
end
-- Programs started from Neovim (:terminal, lazygit, ...) must not report for this terminal.
vim.env.OSC7577_TOKEN = nil

local dir = vim.fs.joinpath(vim.fn.stdpath 'state', 'sessions')
local max_age_days = 30
local session ---@type string?
local saving = false

---@return integer? # pid of the TUI, the process Rex sees. It isn't our parent anymore after `:restart`.
local function tui_pid()
  for _, ui in ipairs(vim.api.nvim_list_uis()) do
    local client = vim.api.nvim_get_chan_info(ui.chan).client or {}
    if client.name == 'nvim-tui' then
      return tonumber(vim.tbl_get(client, 'attributes', 'pid'))
    end
  end
end

local function has_file()
  return vim
    .iter(vim.api.nvim_list_bufs())
    :any(function(buf) return vim.bo[buf].buflisted and vim.bo[buf].buftype == '' and vim.api.nvim_buf_get_name(buf) ~= '' end)
end

local function save()
  -- Nothing worth restoring yet. Rex's `detect` rule brings back a bare `nvim`.
  if not session and not has_file() then
    return false
  end
  if not session then
    -- Keep using the session we were resumed from.
    local current = vim.v.this_session
    session = vim.fs.dirname(current) == dir and current
      or vim.fs.joinpath(dir, ('%s-%d-%d.vim'):format(vim.fs.slug(vim.fn.getcwd()), os.time(), vim.fn.getpid()))
  end
  vim.fn.mkdir(dir, 'p')

  -- Skip plugin windows, and never rerun terminal commands on resume.
  local sessionoptions = vim.o.sessionoptions
  vim.o.sessionoptions = 'buffers,curdir,folds,help,tabpages,winsize'
  saving = true
  local ok = pcall(vim.cmd.mksession, { args = { vim.fn.fnameescape(session) }, bang = true })
  saving = false
  vim.o.sessionoptions = sessionoptions
  return ok
end

local function report()
  local pid = tui_pid()
  if not pid then
    return
  end
  local argv = vim.iter({ 'nvim', '-S', session }):map(vim.base64.encode):join ','
  local body = ('pid=%d:time=%d:argv=%s'):format(pid, os.time(), argv)
  vim.api.nvim_ui_send(('\27]7577;%s:mac=%s\27\\'):format(body, vim.fn.sha256(body .. ':' .. token)))
end

local group = vim.api.nvim_create_augroup('rex-resume', { clear = true })
local timer = assert(vim.uv.new_timer())

-- Rex can go away without warning, so save as the layout changes instead of only on exit.
vim.api.nvim_create_autocmd({ 'BufWinEnter', 'BufWritePost', 'WinClosed', 'TabClosed', 'DirChanged', 'FocusLost' }, {
  group = group,
  callback = function()
    timer:start(
      1000,
      0,
      vim.schedule_wrap(function()
        if tui_pid() and save() then
          report()
        end
      end)
    )
  end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    timer:stop()
    -- Capture the final cursor positions. The file is kept even on a normal quit, because Neovim
    -- can't tell that apart from its terminal going away. Rex forgets it when you quit yourself.
    if session then
      save()
    end
  end,
})

-- `:restart` writes its own session, then starts the new server with a copy of our environment.
-- Hand it the token for just that long. (`:restart!` has no such hook, so it stops reporting.)
vim.api.nvim_create_autocmd('SessionWritePre', {
  group = group,
  callback = function()
    if not saving then
      vim.env.OSC7577_TOKEN = token
      vim.schedule(function() vim.env.OSC7577_TOKEN = nil end)
    end
  end,
})

-- Remove sessions that nothing resumed.
vim.schedule(function()
  for name in vim.fs.dir(dir) do
    local path = vim.fs.joinpath(dir, name)
    local stat = vim.uv.fs_stat(path)
    if stat and stat.type == 'file' and os.time() - stat.mtime.sec > max_age_days * 24 * 60 * 60 then
      vim.uv.fs_unlink(path)
    end
  end
end)

-- vim: ts=2 sts=2 sw=2 et
