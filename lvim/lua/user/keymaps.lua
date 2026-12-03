-- Locals to shorten what I need to write to remap keys
local opts = { noremap = true, silent = true }

-- Shorten function name
local keymap = vim.api.nvim_set_keymap

-- Modes
--  normal_mode = "n"
--  insert_mode = "i"
--  visual_mode = "v"
--  visual_block_mode = "x"
--  term_mode = "t"
--  command_mode = "c"

-- Note that keymap is a function that calls "vim.api.nvim_set_keymap"
-- opts is a list with options for the keyman function, same as term_opts

-- Normal Mode --
keymap("n", "<C-h>", "<C-w>h", opts)
keymap("n", "<C-j>", "<C-w>j", opts)
keymap("n", "<C-k>", "<C-w>k", opts)
keymap("n", "<C-l>", "<C-w>l", opts)

-- Tabs --
keymap("n", "<C-t>", ":tabnew %<cr>", opts)
keymap("n", "<C-c>", ":tabclose<cr>", opts)
keymap("n", [[c-\]], ":tabonly<cr>", opts)

-- Resize with arrows
keymap("n", "<C-Up>", ":resize +2<CR>", opts)
keymap("n", "<C-Down>", ":resize -2<CR>", opts)
keymap("n", "<C-Left>", ":vertical resize -2<CR>", opts)
keymap("n", "<C-Right>", ":vertical resize +2<CR>", opts)

-- Buffer Navigation --
-- Buffers are "kind of" like tabs, to navigate between them we can use ":bNext"
-- Here we map "Shift-l" and "Shift-h" for next and previous buffers
keymap("n", "<S-l>", ":bNext<CR>", opts)
keymap("n", "<S-h>", ":bprevious<CR>", opts)

-- Visual Mode --
-- Stay in indent mode
keymap("v", "<", "<gv", opts)
keymap("v", ">", ">gv", opts)

-- Move selection up and down
keymap("v", "<A-j>", ":m .+1<CR>==", opts)
keymap("v", "<A-k>", ":m .-2<CR>==", opts)

-- Now we remap "p" so that what we yanked first stays there
keymap("v", "p", '"_dP', opts)

-- Visual Block --
-- Move text up and down
keymap("x", "J", ":move '>+1<CR>gv-gv", opts)
keymap("x", "K", ":move '<-2<CR>gv-gv", opts)
keymap("x", "<A-j>", ":move '>+1<CR>gv-gv", opts)
keymap("x", "<A-k>", ":move '<-2<CR>gv-gv", opts)

-- Terminal navigation ---
keymap("t", "<esc>", "<C-\\><C-n>", opts)
keymap("n", "<C-\\>", ":terminal<CR>a", opts)

-- [[ Highlight on yank ]]
-- See `:help vim.highlight.on_yank()`
local highlight_group = vim.api.nvim_create_augroup("YankHighlight", { clear = true })
vim.api.nvim_create_autocmd("TextYankPost", {
	callback = function()
		vim.highlight.on_yank()
	end,
	group = highlight_group,
	pattern = "*",
})

-- Remap keys to allow for softwrapped navigations
keymap("n", "j", "gj", opts)
keymap("n", "k", "gk", opts)

-- Map keys for diagnostics
keymap("n", "gl", ":lua vim.diagnostic.open_float()<CR>", opts)

-- Global config for how jump behaves
vim.diagnostic.config({
    jump = {
        on_jump = function(_, bufnr)
            vim.diagnostic.open_float({
                bufnr = bufnr,
                scope = "cursor",
                focus = false,
            })
        end,
    },
})
keymap("n", "<leader>ww", ":lua vim.diagnostic.jump({ count = 1 })<CR>", opts)

-- List of diagnostics
keymap("n", "<leader>xx", ":lua vim.diagnostic.setloclist()<CR>", opts)

-- Hide highlight after search
keymap("n", "<Esc>", "<cmd>nohlsearch<CR>", opts)

-- Format buffer
keymap("n", "<leader>fb", ":lua vim.lsp.buf.format<CR>", opts)

-- Find files and text
keymap('n', '<leader>ff', ":Pick files<CR>", opts)
keymap('n', '<leader>bb', ":Pick buffers<CR>", opts)
-- keymap('n', '<leader>tt', ":Pick grep_live<CR>", opts)
keymap('n', '<leader>tt', ":Pick grep tool='rg' method='plain'<CR>", opts)

-- NvimTree
keymap("n", "<leader>e", ":NvimTreeToggle<CR>", opts)

-- Git integration
keymap("n", "<leader>gg", ":Gitsigns preview_hunk<CR>", opts)
keymap("n", "<leader>gf", ":Gitsigns next_hunk<CR>", opts)
keymap("n", "<leader>gu", ":Gitsigns reset_hunk<CR>", opts)
keymap("n", "<leader>gbu", ":Gitsigns reset_buffer<CR>", opts)

------------------------------------------------------------
-- [[ Julia ]] --
------------------------------------------------------------
vim.api.nvim_create_autocmd("TermOpen", {
    group = vim.api.nvim_create_augroup("custom-term-open", { clear = true }),
    callback = function()
        vim.opt_local.number = false
        vim.opt_local.relativenumber = false
    end,
})

local job_id = 0
vim.keymap.set("n", "<space>js", function()
    vim.cmd.vnew()
    vim.cmd.term("julia")
    vim.cmd.wincmd("J")
    vim.api.nvim_win_set_height(0, 15)

    job_id = vim.bo.channel
end)

------------------------------------------------------------
-- [[ Python ]] --
------------------------------------------------------------
vim.api.nvim_create_autocmd("TermOpen", {
    group = vim.api.nvim_create_augroup("custom-term-open", { clear = true }),
    callback = function()
        vim.opt_local.number = false
        vim.opt_local.relativenumber = false
    end,
})

local job_id = 0
vim.keymap.set("n", "<space>py", function()
    vim.cmd.vnew()
    vim.cmd.term("conda activate ./env")
    vim.cmd.term("python3")
    vim.cmd.wincmd("J")
    vim.api.nvim_win_set_height(0, 15)

    job_id = vim.bo.channel
end)


------------------------------------------------------------
-- [[ Typst ]] --
------------------------------------------------------------
vim.api.nvim_create_user_command("OpenPdf", function()
    local filepath = vim.api.nvim_buf_get_name(0)
    if filepath:match("%.typ$") then
        local pdf_path = filepath:gsub("%.typ$", ".pdf")
        vim.system({ "open", pdf_path })
    end
end, {})

-- Typst compile is <leader>tc, followed by <leader>tv shows PDF
keymap("n", "<leader>tc", ":LspTinymistExportPdf<CR>", opts)
keymap("n", "<leader>tv", ":OpenPdf<CR>", opts)

-- Preview is done with <leader>tp
keymap("n", "<leader>tp", ":TypstPreviewToggle<CR>", opts)

-- Update packages using native package manager
vim.api.nvim_create_user_command('UpdatePackages', function()
    vim.pack.update()
    vim.cmd('write')
end, { desc = "Fetch and update packages" })

-- Update plugins
keymap("n", "<leader>pu", ":UpdatePackages<CR>", opts)

-- keymap for sending selected region
vim.keymap.set("v", "<leader>ss", "<Plug>SlimeRegionSend", { remap = true, silent = false })

------------------------------------------------------------
-- [[ Quarto ]] --
------------------------------------------------------------
keymap("n", "<leader>qq", ":QuartoPreviewFile<CR>", opts)
keymap("n", "<leader>qc", ":QuartoClosePreview<CR>", opts)

-- For previewing files in Quarto Projects
vim.api.nvim_create_user_command("QuartoPreviewFile", function()
    local file = vim.api.nvim_buf_get_name(0)

    if file == "" then
        vim.notify("No file in current buffer", vim.log.levels.ERROR)
        return
    end

    local file_dir = vim.fs.dirname(file)
    local quarto_yml = vim.fs.find("_quarto.yml", {
        path = file_dir,
        upward = true,
    })[1]

    local root = quarto_yml and vim.fs.dirname(quarto_yml) or file_dir

    local current_tabpage = vim.api.nvim_get_current_tabpage()

    vim.cmd("tabnew")
    vim.fn.termopen({ "quarto", "preview", file }, {
        cwd = root,
    })

    local quarto_output_buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_set_current_tabpage(current_tabpage)
    vim.api.nvim_buf_set_var(0, "quartoOutputBuf", quarto_output_buf)
end, {})

vim.keymap.set("n", "<leader>qf", "<cmd>QuartoPreviewFile<cr>", {
    desc = "Preview current Quarto file",
})

------------------------------------------------------------
-- [[ Matlab ]] --
------------------------------------------------------------
vim.api.nvim_create_autocmd("TermOpen", {
    group = vim.api.nvim_create_augroup("custom-term-open", { clear = true }),
    callback = function()
        vim.opt_local.number = false
        vim.opt_local.relativenumber = false
    end,
})

local job_id = 0
vim.keymap.set("n", "<space>mm", function()
    vim.cmd.vnew()
    vim.cmd.term("matlab -nodesktop")
    vim.cmd.wincmd("J")
    vim.api.nvim_win_set_height(0, 15)

    job_id = vim.bo.channel
end)
