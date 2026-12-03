-- these two should be set before vim-slime loads
vim.g.slime_target = "neovim"
vim.g.slime_no_mappings = true

-- Plugins
vim.pack.add({
	-- UI plugins
	{ src = "https://github.com/rose-pine/neovim" },
	{ src = "https://github.com/lukas-reineke/indent-blankline.nvim" },
    { src = "https://github.com/nvim-mini/mini.icons" },
    { src = "https://github.com/nvim-tree/nvim-web-devicons" },
    { src = 'https://github.com/ThorstenRhau/token', version = vim.version.range('*') },

	-- Treesitter and LSP configs
	{ src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
	{ src = "https://github.com/neovim/nvim-lspconfig" },
	{ src = "https://github.com/mason-org/mason.nvim" },

	-- Find files/text
	{ src = "https://github.com/nvim-mini/mini.pick" },
	{ src = "https://github.com/nvim-tree/nvim-tree.lua" },

	-- Language specific plugins
	{ src = "https://github.com/chomosuke/typst-preview.nvim" },
	{ src = "https://github.com/lervag/vimtex" },
	{ src = "https://github.com/R-nvim/R.nvim" },
	{ src = "https://github.com/quarto-dev/quarto-nvim" },
	{ src = "https://github.com/jmbuhr/otter.nvim" },

	-- Completion
	{ src = "https://github.com/saghen/blink.cmp", version = vim.version.range("1.*")},
	{ src = "https://github.com/L3MON4D3/LuaSnip" },
	{ src = "https://github.com/rafamadriz/friendly-snippets" },
	{ src = "https://github.com/folke/lazydev.nvim" },

    -- Copilot completion
    { src = "https://github.com/zbirenbaum/copilot.lua" },
    { src = "https://github.com/giuxtaposition/blink-cmp-copilot" },

	-- Git
	{ src = "https://github.com/lewis6991/gitsigns.nvim" },

    -- Code runner
    { src = "https://github.com/jpalardy/vim-slime" },

    -- Markdown preview
    { src = "https://github.com/brianhuster/live-preview.nvim" },
})

-- LSP capabilities (blink.cmp adds snippet support)
vim.lsp.config('*', {
    capabilities = require('blink.cmp').get_lsp_capabilities(),
})

-- Enable LSPs
vim.lsp.enable({
    "lua_ls", "texlab", "r_language_server",
    "matlab_ls", "marksman", "pyright",
    "tinymist", "julials"
})

-- Require Julia config
require("user.lsp_julia")

-- -- Colors
-- require("rose-pine").setup({
--     variant = "moon",
-- })
-- vim.cmd("colorscheme rose-pine")
-- vim.cmd(":hi statusline guibg=NONE")

-- Color token
local token = require('token')

---@type token.Config
local config = {
  transparent = false,
  plugins = { gitsigns = true, snacks = true },
}

token.setup(config)
vim.cmd.colorscheme('token-ultra') -- or 'token-ultra', 'token-flint', 'token-temper'

-- Options and keymaps
require("user.options")
require("user.keymaps")
require("user.clean_pack")

-- Require packages for setup (defaults)
local pick = require("mini.pick")
pick.setup()

-- Prefer including hidden files in file picker when rg/fd are available
pick.registry.files = function(local_opts)
    local cwd = nil
    if type(local_opts) == 'table' then
        cwd = local_opts.cwd
        local_opts.cwd = nil
    end
    local opts = {
        source = {
            cwd = cwd,
            show = function(buf_id, items, query) pick.default_show(buf_id, items, query, { show_icons = true })
            end
        }
    }
    if vim.fn.executable('rg') == 1 then
        local cmd = { 'rg', '--files', '--hidden', '--color=never', '--glob', '!.git/**' }
        return pick.builtin.cli({ command = cmd, spawn_opts = { cwd = cwd } }, opts)
    elseif vim.fn.executable('fd') == 1 then
        local cmd = { 'fd', '--type=f', '--hidden', '--color=never', '--exclude', '.git' }
        return pick.builtin.cli({ command = cmd, spawn_opts = { cwd = cwd } }, opts)
    else
        return pick.builtin.files(local_opts, opts)
    end
end
require('mini.icons').setup()
require("mason").setup()
require("ibl").setup()
require("gitsigns").setup()

-- Config tree
require("user.nvimtree")

-- Require treesitter
require("nvim-treesitter").install({ "bash", "css", "csv", "lua",
        "latex", "r", "rnoweb", "yaml",
        "markdown", "markdown_inline", "matlab", "python",
        "typst", "julia", "query", "vim", "vimdoc" })

-- Start TS for filetypes
vim.api.nvim_create_autocmd('FileType', {
    pattern = { "julia", "lua", "python", "r", "markdown", "yaml", "matlab" },
    callback = function()
        vim.treesitter.start()
    end,
})

-- Setup copilot for backend ONLY, let blink handle completions
require("copilot").setup({
    copilot_node_command = vim.fn.expand("~/.nvm/versions/node/v24.14.0/bin/node"),
    suggestion = { enabled = false },
    panel = { enabled = false },
})

-- Config completion
local luasnip_loader = require('luasnip.loaders.from_vscode')
luasnip_loader.lazy_load()
luasnip_loader.lazy_load({ paths = { vim.fn.stdpath("config") .. "/snippets" } })
require('blink.cmp').setup({
    keymap = {
        preset = "default",
        ['<CR>'] = { 'accept', 'fallback' },
        ['<Tab>'] = { 'select_next', 'fallback' },
        ['<S-Tab>'] = { 'select_prev', 'fallback' },
    },
    appearance = { nerd_font_variant = 'mono' },
    completion = {
        documentation = { auto_show = false },
        list = { selection = { preselect = false } },
        menu = {
            draw = {
                columns = {
                    { "label", "label_description", gap = 5 },
                    { "kind_icon", "kind", gap = 1 }
                },
            }
        }
    },
    sources = {
        default = { 'lsp', 'path', 'snippets', 'lazydev', 'copilot' },
        providers = {
            lazydev = {
                module = 'lazydev.integrations.blink',
                score_offset = 100
            },
            copilot = {
                name = 'copilot',
                module = 'blink-cmp-copilot',
                score_offset = 100,
                async = true,
            },
        },
    },
    snippets = { preset = 'luasnip' },
    fuzzy = { implementation = "lua" },

    -- No completions in the command line given by blink
    cmdline = { enabled = false },

    -- Shows a signature help window while you type arguments for a function
    signature = { enabled = true },
})

-- Config R
require("r").setup({
    rconsole_width = 0,
    disable_cmds = {
        "RSendFunction",
        "RESendFunction",
        "RDSendFunction",
        "RSendMBlock",
        "RESendMBlock",
        "RDSendMBlock",
        "REDSendMBlock",
    },
})

-- Vim-Slime
vim.g.slime_input_pid = false
vim.g.slime_suggest_default = true
vim.g.slime_menu_config = false
vim.g.slime_neovim_ignore_unlisted = false

-- Quarto
require("quarto").setup({
    lspFeatures = {
        enabled = true,
        languages = { "r", "julia" },
        completion = { enabled = true },
    },
    codeRunner = { enabled = false },
})
require("otter").setup()

-- Typst
require("typst-preview").setup {
    debug = false,
    dependencies_bin = {
        ['tinymist'] = 'tinymist',
    },
}

-- Latex synctex
vim.g.vimtex_view_method = 'zathura'
vim.g.vimtex_view_general_viewer = 'zathura'

-- Experimental UI2: floating cmdline and messages
vim.o.cmdheight = 1
require("vim._core.ui2").enable({
	enable = true,
	msg = {
		targets = {
			[""] = "msg",
			empty = "cmd",
			bufwrite = "msg",
			confirm = "cmd",
			emsg = "pager",
			echo = "msg",
			echomsg = "msg",
			echoerr = "pager",
			completion = "cmd",
			list_cmd = "pager",
			lua_error = "pager",
			lua_print = "msg",
			progress = "pager",
			rpc_error = "pager",
			quickfix = "msg",
			search_cmd = "cmd",
			search_count = "cmd",
			shell_cmd = "pager",
			shell_err = "pager",
			shell_out = "pager",
			shell_ret = "msg",
			undo = "msg",
			verbose = "pager",
			wildlist = "cmd",
			wmsg = "msg",
			typed_cmd = "cmd",
		},
		cmd = {
			height = 0.5,
		},
		dialog = {
			height = 0.5,
		},
		msg = {
			height = 0.3,
			timeout = 5000,
		},
		pager = {
			height = 0.5,
		},
	},
})


-- LSP progress
vim.api.nvim_create_autocmd("LspProgress", {
    callback = function(ev)
        local client = vim.lsp.get_client_by_id(ev.data.client_id)
        if not client then return end

        local value = ev.data.params.value
        local msg = ("%s [%s]"):format(
            value.kind == "end" and "✓" or "",
            client.name
        )

        vim.api.nvim_echo({ { msg or 'done' } }, false, {
            id = 'lsp.' .. ev.data.client_id,
            kind = 'progress',
            source = 'vim.lsp',
            title = value.title,
            status = value.kind ~= 'end' and 'running' or 'success',
            percent = value.percentage,
        })
    end,
})

-- Require preview for markdown
require('livepreview.config').set()
