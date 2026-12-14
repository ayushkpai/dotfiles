local M = {}

local ns = vim.api.nvim_create_namespace("ap.env_mask")

local enabled = true

local function is_env(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return false
  end
  local filetype = vim.bo[buf].filetype
  if filetype == "env" or filetype == "dotenv" then
    return true
  end
  local base = vim.fs.basename(name)
  return base == ".env" or base:match("^%.env%.[%w_%-%.]+$") ~= nil or base:match("%.env$") ~= nil
end

local function restore_window(win)
  local conceallevel = vim.w[win].ap_env_mask_cole
  if conceallevel == nil then
    return
  end
  vim.wo[win].conceallevel = conceallevel
  vim.wo[win].concealcursor = vim.w[win].ap_env_mask_cocu or ""
  vim.w[win].ap_env_mask_cole = nil
  vim.w[win].ap_env_mask_cocu = nil
end

local function update_window(win, buf)
  if not enabled or not is_env(buf) then
    restore_window(win)
    return
  end
  if vim.w[win].ap_env_mask_cole == nil then
    vim.w[win].ap_env_mask_cole = vim.wo[win].conceallevel
    vim.w[win].ap_env_mask_cocu = vim.wo[win].concealcursor
  end
  vim.wo[win].conceallevel = 2
  vim.wo[win].concealcursor = "nvic"
end

local function value_range(line)
  local start_col, value = line:match("^%s*[%w_%.%-]+%s*=%s*()(.*)$")
  if not start_col then
    start_col, value = line:match("^%s*export%s+[%w_%.%-]+%s*=%s*()(.*)$")
  end
  if not start_col or value == "" then
    return nil
  end

  local quote = value:sub(1, 1)
  if quote == '"' or quote == "'" then
    local close = value:find(quote, 2, true)
    if not close then
      return nil
    end
    if close <= 2 then
      return nil
    end
    return start_col + 1, start_col + close - 2
  end

  local end_col = #line
  local comment = value:find("%s#")
  if comment then
    end_col = start_col + comment - 2
  end
  while end_col >= start_col and line:sub(end_col, end_col):match("%s") do
    end_col = end_col - 1
  end
  if end_col < start_col then
    return nil
  end
  return start_col, end_col
end

local function char_widths(text)
  local chars = {}
  local index = 1
  while index <= #text do
    local byte = text:byte(index)
    local len = 1
    if byte >= 0xF0 then
      len = 4
    elseif byte >= 0xE0 then
      len = 3
    elseif byte >= 0xC0 then
      len = 2
    end
    chars[#chars + 1] = { index, len }
    index = index + len
  end
  return chars
end

local function refresh(buf)
  if not enabled or not vim.api.nvim_buf_is_loaded(buf) or not is_env(buf) then
    return
  end

  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for row, line in ipairs(lines) do
    local start_col, end_col = value_range(line)
    if start_col then
      local segment = line:sub(start_col, end_col)
      for _, char in ipairs(char_widths(segment)) do
        local col = start_col - 1 + char[1] - 1
        vim.api.nvim_buf_set_extmark(buf, ns, row - 1, col, {
          end_col = col + char[2],
          conceal = "*",
          hl_group = "Comment",
        })
      end
    end
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    update_window(win, buf)
  end
end

function M.toggle()
  enabled = not enabled

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and is_env(buf) then
      if enabled then
        refresh(buf)
      else
        vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
          restore_window(win)
        end
      end
    end
  end

  vim.notify("Env mask: " .. (enabled and "hidden" or "visible"))
end

function M.setup()
  local group = vim.api.nvim_create_augroup("ap-env-mask", { clear = true })

  vim.api.nvim_create_user_command("EnvToggle", M.toggle, {
    desc = "Toggle .env value masking",
  })
  vim.keymap.set("n", "<leader>et", M.toggle, { desc = "[E]nv [T]oggle value masking" })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
    group = group,
    callback = function(args)
      refresh(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertLeave" }, {
    group = group,
    callback = function(args)
      refresh(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("BufWinLeave", {
    group = group,
    callback = function()
      restore_window(vim.api.nvim_get_current_win())
    end,
  })
end

return M
