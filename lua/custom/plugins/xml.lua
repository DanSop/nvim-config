-- XML opens as a tree: every element folds, and the file starts zoomed to the
-- first level that has more than one element. zo/zc open and close one, zr/zm
-- go a level deeper or back up.
-- Folds come from counting tags per line, not treesitter: the treesitter XML
-- parser needs minutes on a 14 MB linker map, so it is also stopped on big files.

local BIG_FILE_BYTES = 1024 * 1024

-- Fold level after each line, cached per buffer until the text changes
local cache = {}

local function tag_depth_change(line)
  line = line:gsub('<!%[CDATA%[.-%]%]>', ''):gsub('<!%-%-.-%-%->', '')
  local _, opens = line:gsub('<[%w_:]', '')
  local _, closes = line:gsub('</', '')
  local _, self_closes = line:gsub('/>', '')
  return opens - closes - self_closes
end

local function compute_folds(buf)
  local exprs, starts_per_level = {}, {}
  local level = 0
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local change = tag_depth_change(line)
    if change > 0 then
      level = level + change
      exprs[i] = '>' .. level
      starts_per_level[level] = (starts_per_level[level] or 0) + 1
    elseif change < 0 then
      exprs[i] = '<' .. level
      level = math.max(level + change, 0)
    else
      exprs[i] = level
    end
  end
  cache[buf] = { tick = vim.b[buf].changedtick, exprs = exprs, starts_per_level = starts_per_level }
  return cache[buf]
end

local function folds_for(buf)
  local entry = cache[buf]
  if entry and entry.tick == vim.b[buf].changedtick then return entry end
  return compute_folds(buf)
end

function _G.xml_foldexpr(lnum) return folds_for(vim.api.nvim_get_current_buf()).exprs[lnum] or 0 end

-- Open levels that hold a single element (<DOCUMENT>, <LINKPROJECT>) so the first
-- screen shows the elements worth choosing between
local function first_useful_level(buf)
  local starts_per_level = folds_for(buf).starts_per_level
  local level = 0
  while starts_per_level[level + 1] == 1 do
    level = level + 1
  end
  return level
end

local group = vim.api.nvim_create_augroup('custom-xml', { clear = true })

vim.api.nvim_create_autocmd('FileType', {
  group = group,
  pattern = 'xml',
  callback = function(ev)
    if vim.fn.getfsize(ev.file) > BIG_FILE_BYTES then vim.treesitter.stop(ev.buf) end
    vim.wo[0][0].foldmethod = 'expr'
    vim.wo[0][0].foldexpr = 'v:lua.xml_foldexpr(v:lnum)'
    vim.wo[0][0].foldlevel = first_useful_level(ev.buf)
  end,
})

vim.api.nvim_create_autocmd('BufWipeout', {
  group = group,
  callback = function(ev) cache[ev.buf] = nil end,
})
