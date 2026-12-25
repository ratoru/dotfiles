-- Rex configuration. Check with `rex config check`, apply with `rex config reload`.

-- Resume Neovim with the session it reported (see nvim/lua/rex-resume.lua). `-S` runs the file
-- as a script, so only trust Neovim's own session directory.
rex.set("resume.trust.nvim", {
	command = { "nvim", "-S", rex.match.under("~/.local/state/nvim/sessions") },
})

-- Neovim without any files open reports nothing: bring back the dashboard.
rex.set("resume.trust.nvim-bare", {
	command = { "nvim" },
	detect = true,
})
