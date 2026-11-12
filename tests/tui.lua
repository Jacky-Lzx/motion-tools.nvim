vim.opt.runtimepath:prepend(vim.fn.getcwd())
if vim.env.MOTION_TOOLS_PARSER_DIR then
  vim.opt.runtimepath:append(vim.env.MOTION_TOOLS_PARSER_DIR)
end
vim.o.swapfile, vim.o.shadafile = false, "NONE"
vim.o.timeoutlen, vim.o.ttimeoutlen = 250, 20
vim.g.mapleader = " "
local tools = require("motion_tools")
local View = require("motion_tools.view")
local Session = require("motion_tools.session")
tools.setup({ labels = "asdf", mappings = true })
if vim.env.MOTION_TOOLS_NVIM_INIT then
  -- Temporary session mappings only. The user's config files are never edited.
  for lhs, action in pairs({
    [" f"] = tools.jump,
    [" F"] = tools.treesitter,
    [" j"] = tools.lines,
    [" k"] = tools.lines,
  }) do
    vim.keymap.set({ "n", "x", "o" }, lhs, action)
  end
  for _, lhs in ipairs({ "n", "N", "*", "#", "g*", "g#" }) do
    vim.keymap.set("n", lhs, function()
      tools.search(lhs)
    end)
  end
  vim.keymap.set("c", "<C-f>", tools.cmdline_jump, { expr = true })
  vim.keymap.set({ "n", "x", "o" }, "]i", function()
    tools.navigate("indent", "next", { change = "more" })
  end)
  vim.keymap.set("n", "]d", function()
    tools.navigate("diagnostic", "next")
  end)
end
vim.keymap.set({ "n", "x", "o" }, " m", function()
  tools.treesitter({ search = true })
end)
local directory = assert(vim.env.MOTION_TOOLS_TEST_DIR)
local origin = vim.api.nvim_get_current_win()
local buf = vim.api.nvim_get_current_buf()
local tests, index, finished, assertions, executed = {}, 0, false, 0, 0
local errors = {}
vim.notify = function(message, level)
  if level == vim.log.levels.ERROR then
    errors[#errors + 1] = tostring(message)
  end
end
local function check(value, message)
  assert(value, message)
  assertions = assertions + 1
end
local function text()
  return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end
local function position(row, col)
  check(
    vim.deep_equal(vim.api.nvim_win_get_cursor(0), { row, col }),
    "position: " .. vim.inspect(vim.api.nvim_win_get_cursor(0))
  )
end
local function reset(lines, row, col)
  vim.cmd("silent! normal! " .. vim.api.nvim_replace_termcodes("<Esc>", true, false, true))
  vim.api.nvim_set_current_win(origin)
  vim.cmd("silent! only!")
  vim.api.nvim_win_set_buf(origin, buf)
  vim.bo[buf].filetype = ""
  vim.o.selection, vim.wo.virtualedit = "inclusive", ""
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines or { "alpha beta gamma", "  beta", "tail" })
  vim.api.nvim_win_set_cursor(origin, { row or 1, col or 0 })
  vim.fn.setreg("/", "previous-search")
  vim.fn.setreg("a", "")
end
local function case(name, input, setup, verify)
  tests[#tests + 1] = { name = name, input = input, setup = setup, verify = verify }
end
local continuation_index = 0
local function continuation(input)
  continuation_index = continuation_index + 1
  vim.fn.writefile(
    { tests[index].name .. ":continue:" .. continuation_index, vim.json.encode(input) },
    directory .. "/stage"
  )
end
local deferred_failure
local function inspect_prompt(callback)
  local function run()
    vim.cmd("redraw!")
    local ok, err = xpcall(callback, debug.traceback)
    if not ok then
      deferred_failure = err
      continuation("\27")
    end
  end
  vim.defer_fn(function()
    if vim.env.MOTION_TOOLS_NVIM_INIT and package.loaded["notification-tools"] then
      require("notification-tools").dismiss()
      vim.defer_fn(run, 30)
    else
      run()
    end
  end, 120)
end
local function screen(win, row, col)
  local pos = vim.fn.screenpos(win, row, col)
  return vim.fn.screenstring(pos.row, pos.col)
end
case("syntax-boundary-overlays", " T", function()
  reset({ string.rep("x", 60) })
  local ts = require("motion_tools.treesitter")
  local ancestors = ts.ancestors
  ts.ancestors = function()
    local Match = require("motion_tools.match")
    return { Match.range(origin, 0, 0, 0, 21), Match.range(origin, 0, 0, 0, 41) }
  end
  vim.keymap.set("n", " T", tools.treesitter)
  tests[index].restore_ancestors = function()
    ts.ancestors = ancestors
    vim.keymap.del("n", " T")
  end
  inspect_prompt(function()
    check(Session.active, "syntax prompt not active")
    check(screen(origin, 1, 1) == "s", "outer shared start key should come first")
    check(screen(origin, 1, 2) == "a", "inner shared start key should come last")
    check(screen(origin, 1, 3) == "x", "extra start decoration")
    check(screen(origin, 1, 21) == "a", "inner end key missing")
    check(screen(origin, 1, 22) == "x", "extra inner end decoration")
    check(screen(origin, 1, 41) == "s", "outer end key missing")
    check(screen(origin, 1, 42) == "x", "extra outer end decoration")
    position(1, 0)
    continuation("s")
  end)
end, function()
  tests[index].restore_ancestors()
  check(vim.fn.mode() == "v", "syntax overlay selection lost")
  position(1, 40)
  check(next(View.windows) == nil, "syntax overlays leaked")
  check(text() == string.rep("x", 60), "overlay changed buffer")
end)
tests[#tests].wait = true
for _, mode in ipairs({ "normal", "visual", "operator", "cancel" }) do
  case(
    "syntax-scroll-" .. mode,
    (mode == "operator" and '"ay' or mode == "visual" and "v" or "") .. " T",
    function()
      local lines = {}
      for i = 1, 100 do
        lines[i] = string.rep("x", 60)
      end
      reset(lines)
      local ts = require("motion_tools.treesitter")
      local ancestors = ts.ancestors
      ts.ancestors = function()
        local Match = require("motion_tools.match")
        return { Match.range(origin, 0, 0, 15, 10), Match.range(origin, 0, 0, 70, 10) }
      end
      vim.keymap.set({ "n", "x", "o" }, " T", tools.treesitter)
      tests[index].restore_ancestors = function()
        ts.ancestors = ancestors
        vim.keymap.del({ "n", "x", "o" }, " T")
      end
      local steps =
        { { "\4", 1 }, { "\21", -1 }, { "\6", 1 }, { "\2", -1 }, { "\5", 1 }, { "\25", -1 } }
      local function step(i)
        check(Session.active, "scroll ended syntax session")
        check(#vim.api.nvim_list_wins() == 2, "unexpected syntax side panel")
        if not steps[i] then
          continuation(mode == "cancel" and "\27" or "s")
          return
        end
        local top = vim.fn.line("w0")
        inspect_prompt(function()
          local next_top = vim.fn.line("w0")
          check((next_top - top) * steps[i][2] > 0, "viewport did not scroll at step " .. i)
          if next_top == 1 then
            check(screen(origin, 1, 1) == "s", "outer boundary label lost after scroll")
          end
          step(i + 1)
        end)
        continuation(steps[i][1])
      end
      inspect_prompt(function()
        step(1)
      end)
    end,
    function()
      tests[index].restore_ancestors()
      check(next(View.windows) == nil, "scroll labels leaked")
      if mode == "operator" then
        check(
          vim.fn.getreg("a") == string.rep(string.rep("x", 60) .. "\n", 70) .. string.rep("x", 10),
          "scroll broke pending yank"
        )
      elseif mode == "cancel" then
        position(1, 0)
        check(vim.fn.line("w0") == 1, "cancel did not restore viewport")
      else
        check(vim.fn.mode() == "v", "scroll lost Visual selection")
        position(71, 9)
        check(vim.fn.getpos("v")[2] == 1, "scroll changed range start")
      end
    end
  )
  tests[#tests].wait = true
end
case("live-render-and-stability", " fbe", function()
  reset({ "beta bell" })
  inspect_prompt(function()
    check(Session.active, "live prompt not active")
    check(screen(origin, 1, 1) == "b" and screen(origin, 1, 2) == "e", "query was obscured")
    check(screen(origin, 1, 3) == "a", "first live label missing")
    check(screen(origin, 1, 8) == "s", "second live label missing")
    position(1, 0)
    check(#vim.api.nvim_buf_get_extmarks(buf, View.ns, 0, -1, {}) == 0, "live marks persisted")
    inspect_prompt(function()
      check(Session.active, "continuation jumped prematurely")
      check(screen(origin, 1, 9) == "s", "surviving live label changed")
      continuation("s")
    end)
    continuation("l")
  end)
end, function()
  position(1, 5)
  check(vim.fn.getreg("/") == "previous-search", "live jump changed search register")
end)
tests[#tests].wait = true
case("live-burst-input", " fbeta", function()
  reset({ "start beta bell" })
  inspect_prompt(function()
    check(Session.active, "continuous typing jumped prematurely")
    check(
      vim.api.nvim_buf_get_lines(View.prompt_buf, 0, 1, false)[1]:find("find: beta", 1, true),
      "continuous typing lost query characters"
    )
    continuation("s")
  end)
end, function()
  position(1, 6)
end)
tests[#tests].wait = true
case("live-match-cap", " fbea\r", function()
  tools.setup({ labels = "asdf", mappings = true, max_matches = 1 })
  reset({ "be bea" })
end, function()
  position(1, 3)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("live-overlapping-continuation", " faas\r", function()
  tools.setup({ labels = "as", mappings = true })
  reset({ "aaas" })
end, function()
  position(1, 1)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("live-no-safe-labels", " fbe\rs", function()
  tools.setup({ labels = "as", mappings = true })
  reset({ "bea bes" })
end, function()
  position(1, 4)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("live-label-exhaustion", " fbe\rsa", function()
  reset({ "be be be be be be" })
end, function()
  position(1, 12)
end)
case("live-backspace", " fbel\127s", function()
  reset({ "beta bell" })
end, function()
  position(1, 5)
end)
case("live-return-from-full-labels", " fbe\r\127s", function()
  reset({ "beta bell" })
end, function()
  position(1, 5)
end)
case("live-clear-query", " fbe\21gams", reset, function()
  position(1, 11)
end)
case("live-uppercase-label", " fbeA", function()
  tests[index].case_options = { vim.o.ignorecase, vim.o.smartcase }
  vim.o.ignorecase = false
  tools.setup({ labels = "aAs", mappings = true })
  reset({ "beta bell" })
end, function()
  position(1, 5)
  vim.o.ignorecase, vim.o.smartcase = unpack(tests[index].case_options)
  tools.setup({ labels = "asdf", mappings = true })
end)
for _, smartcase in ipairs({ false, true }) do
  case("live-ignorecase-" .. tostring(smartcase), " fbeA\r", function()
    tests[index].case_options = { vim.o.ignorecase, vim.o.smartcase }
    vim.o.ignorecase, vim.o.smartcase = true, smartcase
    tools.setup({ labels = "aAs", mappings = true })
    reset({ "start beA be" })
  end, function()
    position(1, 6)
    vim.o.ignorecase, vim.o.smartcase = unpack(tests[index].case_options)
    tools.setup({ labels = "asdf", mappings = true })
  end)
end
case("live-unicode", " f中文s", function()
  reset({ "start 中文 end", "中文" })
end, function()
  position(2, 0)
end)
local live_remote
case("live-cross-window", " ftar", function()
  reset({ "source target" })
  vim.cmd("vnew")
  live_remote = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "remote target" })
  vim.api.nvim_set_current_win(origin)
  inspect_prompt(function()
    check(Session.active, "remote live prompt not active")
    local label = View.windows[live_remote][0][1].match.live_label
    check(label and screen(live_remote, 1, 11) == label, "remote live label missing")
    continuation(label)
  end)
end, function()
  check(vim.api.nvim_get_current_win() == live_remote, "live jump did not select remote window")
  position(1, 7)
end)
tests[#tests].wait = true
case("live-remote-continuation", " fbea\r", function()
  reset({ "be" })
  vim.cmd("vnew")
  live_remote = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "bea" })
  vim.api.nvim_set_current_win(origin)
end, function()
  check(
    vim.api.nvim_get_current_win() == live_remote,
    "remote continuation was consumed as a label"
  )
  position(1, 0)
end)
case("live-visual", "v fbes", function()
  reset({ "beta bell" })
end, function()
  check(vim.fn.mode() == "v", "live jump lost Visual mode")
  position(1, 5)
  check(vim.fn.getpos("v")[3] == 1, "live jump moved Visual anchor")
end)
case("live-operator-repeat", "d fgasj0.", function()
  reset({ "alpha beta gamma", "alpha beta gamma" })
end, function()
  check(text() == "gamma\ngamma", "live operator repeat: " .. text())
  check(vim.fn.mode() == "n", "live operator repeat mode")
end)
case("live-operator-cancel", "d fbe\27", reset, function()
  check(text() == "alpha beta gamma\n  beta\ntail", "live cancel executed operator")
  check(vim.fn.mode() == "n", "live operator not cancelled")
end)
case("live-stale-buffer", "d fbe", function()
  reset()
  inspect_prompt(function()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "external change" })
    continuation("s")
  end)
end, function()
  check(text() == "external change" and vim.fn.mode() == "n", "stale live operator executed")
end)
tests[#tests].wait = true
case("live-disabled", " fbe", function()
  tools.setup({ labels = "asdf", mappings = true, live_labels = false })
  reset({ "beta bell" })
  inspect_prompt(function()
    check(Session.active, "disabled live prompt not active")
    check(screen(origin, 1, 3) == "t", "disabled live mode showed labels")
    continuation("\rs")
  end)
end, function()
  position(1, 5)
  tools.setup({ labels = "asdf", mappings = true })
end)
tests[#tests].wait = true
case("live-per-call-disabled", " zbe", function()
  reset({ "beta bell" })
  vim.keymap.set("n", " z", function()
    tools.jump({ live_labels = false })
  end)
  inspect_prompt(function()
    check(Session.active, "per-call disabled prompt not active")
    check(screen(origin, 1, 3) == "t", "per-call opt-out showed live labels")
    continuation("\rs")
  end)
end, function()
  position(1, 5)
  vim.keymap.del("n", " z")
end)
tests[#tests].wait = true
case("live-regex-excluded", " zbe", function()
  reset({ "beta bell" })
  vim.keymap.set("n", " z", function()
    tools.jump({ regex = true })
  end)
  inspect_prompt(function()
    check(Session.active, "regex prompt not active")
    check(screen(origin, 1, 3) == "t", "regex query showed live labels")
    continuation("\rs")
  end)
end, function()
  position(1, 5)
  vim.keymap.del("n", " z")
end)
tests[#tests].wait = true
case("render-per-window", " fbeta\r", function()
  reset()
  vim.cmd("vsplit")
  local other = vim.api.nvim_get_current_win()
  vim.api.nvim_set_current_win(origin)
  inspect_prompt(function()
    check(Session.active, "prompt not active")
    check(
      View.prompt_win and vim.api.nvim_win_get_config(View.prompt_win).focusable == false,
      "missing passive prompt"
    )
    check(
      table
        .concat(vim.api.nvim_buf_get_lines(View.prompt_buf, 0, -1, false))
        :find("motion-tools label:", 1, true),
      "prompt content missing"
    )
    check(screen(origin, 1, 7) == "a", "source label missing from terminal")
    check(screen(other, 1, 7) == "d", "same-buffer labels leaked across windows")
    position(1, 0)
    check(
      #vim.api.nvim_buf_get_extmarks(buf, View.ns, 0, -1, {}) == 0,
      "jump marks are not ephemeral"
    )
    continuation("a")
  end)
end, function()
  position(1, 6)
end)
tests[#tests].wait = true
case("stale-buffer", "d fbeta\r", function()
  reset()
  inspect_prompt(function()
    check(Session.active, "prompt not active")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "external change" })
    continuation("a")
  end)
end, function()
  check(text() == "external change" and vim.fn.mode() == "n", "stale operator executed")
end)
tests[#tests].wait = true
case("stale-window", "d fbeta\r", function()
  reset()
  inspect_prompt(function()
    check(Session.active, "prompt not active")
    local replacement = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(replacement, 0, -1, false, { "replacement" })
    vim.api.nvim_win_set_buf(origin, replacement)
    continuation("a")
  end)
end, function()
  check(text() == "replacement" and vim.fn.mode() == "n", "operator ran in replaced buffer")
end)
tests[#tests].wait = true
case("literal", " fgam\r", reset, function()
  position(1, 11)
  check(vim.fn.getreg("/") == "previous-search", "jump changed search register")
end)
case("cancel", " fbeta\r\27", function()
  reset()
  vim.fn.winrestview({ topline = 1, lnum = 2, col = 2 })
  tests[index].view = vim.fn.winsaveview()
  tests[index].jumps = vim.fn.getjumplist()
end, function()
  check(vim.deep_equal(vim.fn.winsaveview(), tests[index].view), "cancel changed view")
  check(vim.deep_equal(vim.fn.getjumplist(), tests[index].jumps), "cancel changed jumplist")
end)
case("operator-delete", "d fgam\r", reset, function()
  check(text() == "gamma\n  beta\ntail", "operator delete: " .. text())
  check(vim.fn.mode() == "n", "delete mode")
end)
case("operator-register", '"ay fgam\r', reset, function()
  check(vim.fn.getreg("a") == "alpha beta ", "yank register: " .. vim.fn.getreg("a"))
  check(text():find("alpha", 1, true), "yank changed text")
end)
case("operator-cancel", "d fbeta\27", reset, function()
  check(text() == "alpha beta gamma\n  beta\ntail", "cancel executed operator")
  check(vim.fn.mode() == "n", "operator not cancelled")
end)
case("operator-repeat", "d fgam\raj0.", function()
  reset({ "alpha beta gamma", "alpha beta gamma", "tail" })
  inspect_prompt(function()
    tests[index].reasked = Session.active
    if Session.active then
      continuation("gam\ra")
    else
      continuation("")
    end
  end)
end, function()
  check(text() == "gamma\ngamma\ntail", "operator redo: " .. text())
  check(not tests[index].reasked, "dot repeat asked for input")
end)
tests[#tests].wait = true
case("repeat-after-yank", "d fgam\raj0y fbet\raj0.", function()
  reset({ "alpha beta gamma", "alpha beta gamma", "alpha beta gamma" })
end, function()
  check(
    text() == "gamma\nalpha beta gamma\ngamma",
    "yank replaced the deletion's repeat state: " .. text()
  )
end)
case("visual", "v fgam\r", reset, function()
  check(vim.fn.mode() == "v", "visual lost")
  position(1, 11)
  check(vim.fn.getpos("v")[3] == 1, "visual anchor moved")
end)
case("visual-reversed", "v fbeta\ra", function()
  reset(nil, 1, 14)
end, function()
  check(vim.fn.mode() == "v", "reversed visual lost")
  position(1, 6)
  check(vim.fn.getpos("v")[3] == 15, "reversed anchor moved")
end)
case("visual-line", "V fgam\r", reset, function()
  check(vim.fn.mode() == "V", "linewise visual lost")
end)
case("visual-block", "\22 fgam\r", reset, function()
  check(vim.fn.mode() == "\22", "blockwise visual lost")
end)
case("line-jump", " jd", reset, function()
  position(3, 0)
end)
local function line_targets(count)
  local lines = {}
  for i = 1, count do
    lines[i] = "  line " .. i
  end
  reset(lines)
end
case("line-jump-default-uppercase", " jA", function()
  tools.setup({ mappings = true })
  line_targets(27)
end, function()
  position(27, 2)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("line-jump-lowercase", " js", function()
  line_targets(8)
end, function()
  position(2, 2)
end)
case("line-jump-uppercase", " k", function()
  line_targets(8)
  inspect_prompt(function()
    check(Session.active, "line prompt not active")
    check(screen(origin, 1, 3) == "a", "lowercase line label missing")
    check(screen(origin, 5, 3) == "A", "uppercase line label missing")
    continuation("A")
  end)
end, function()
  position(5, 2)
end)
tests[#tests].wait = true
case("line-jump-mixed-alphabet", " jS", function()
  tools.setup({ labels = "aAs", mappings = true })
  line_targets(4)
end, function()
  position(4, 2)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("line-jump-uppercase-alphabet", " ja", function()
  tools.setup({ labels = "AS", mappings = true })
  line_targets(4)
end, function()
  position(3, 2)
  tools.setup({ labels = "asdf", mappings = true })
end)
case("line-jump-prefix", " jsa", function()
  line_targets(9)
end, function()
  position(9, 2)
end)
case("line-jump-visual-uppercase", "v jA", function()
  line_targets(8)
end, function()
  check(vim.fn.mode() == "v", "uppercase line jump lost Visual mode")
  position(5, 2)
  check(vim.fn.getpos("v")[2] == 1, "uppercase line jump moved Visual anchor")
end)
case("line-jump-operator-uppercase", '"ay jA', function()
  line_targets(8)
end, function()
  check(
    vim.fn.getreg("a") == "  line 1\n  line 2\n  line 3\n  line 4\n  ",
    "uppercase line jump yank: " .. vim.fn.getreg("a")
  )
end)
case("backspace", " fbetx\127a\ra", reset, function()
  position(1, 6)
end)
case("unicode", " f中文\ra", function()
  reset({ "zero 中文 end", "中文" })
end, function()
  position(1, 5)
end)
case("label-prefix", " fword\rsa", function()
  reset({ "word word word word word word word word" })
end, function()
  position(1, 20)
end)
local remote
case("cross-window", " ftar\r", function()
  reset({ "source" })
  vim.cmd("vnew")
  remote = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "remote target" })
  vim.api.nvim_set_current_win(origin)
end, function()
  check(vim.api.nvim_get_current_win() == remote, "remote window not selected")
  position(1, 7)
end)
case("jumplist", " ftail\r\15", function()
  reset()
  vim.cmd("clearjumps")
end, function()
  position(1, 0)
end)
case("native-search", "/beta\r", reset, function()
  position(1, 6)
  check(
    #vim.api.nvim_buf_get_extmarks(buf, require("motion_tools.search").ns, 0, -1, {}) == 1,
    "native / lens missing"
  )
end)
case("search-count", "2n", function()
  reset({ "beta beta beta beta" })
  vim.fn.setreg("/", "beta")
  vim.v.searchforward = 1
end, function()
  position(1, 10)
  check(vim.fn.searchcount({ recompute = 1 }).current == 3, "native count changed")
end)
case("search-backwards", "N", function()
  reset({ "beta beta beta beta" }, 1, 10)
  vim.fn.setreg("/", "beta")
  vim.v.searchforward = 1
end, function()
  position(1, 5)
end)
case("word-search", "*", function()
  reset({ "beta beta beta" })
end, function()
  position(1, 5)
  check(vim.fn.getreg("/") == "\\<beta\\>", "word search pattern")
end)
case("cmdline-label", "/beta\6s", reset, function()
  position(2, 2)
  check(vim.fn.getreg("/") == "beta", "cmdline search register")
end)
case("cmdline-cancel", "/beta\6\27", reset, function()
  position(1, 0)
  check(vim.fn.getreg("/") == "previous-search", "cancelled search changed register")
end)
case("indent-operator", "d]i", function()
  reset({ "root", "  child", "tail" })
end, function()
  check(text() == "child\ntail", "indent operator: " .. text())
end)
case("diagnostic-count", "2]d", function()
  reset({ "one", "two", "three", "four" })
  vim.diagnostic.set(
    vim.api.nvim_create_namespace("tui"),
    buf,
    { { lnum = 1, col = 0, message = "one" }, { lnum = 3, col = 0, message = "two" } }
  )
end, function()
  position(4, 0)
end)
if vim.env.MOTION_TOOLS_PARSER_DIR then
  local function lua_source()
    reset({ "local word = '中文'", "print(word)" }, 1, 7)
    vim.bo.filetype = "lua"
  end
  case("syntax-visual", " F a", lua_source, function()
    check(vim.fn.mode() == "v", "syntax selection lost")
    position(1, 9)
    check(vim.fn.getpos("v")[3] == 7, "syntax start")
  end)
  case("syntax-yank", '"ay Fa', lua_source, function()
    check(vim.fn.getreg("a") == "word", "syntax yank: " .. vim.fn.getreg("a"))
  end)
  case("syntax-exclusive", '"ay Fa', function()
    lua_source()
    vim.o.selection = "exclusive"
  end, function()
    check(vim.fn.getreg("a") == "word", "exclusive syntax yank: " .. vim.fn.getreg("a"))
  end)
  case("syntax-search", '"ay mword\ra', lua_source, function()
    check(vim.fn.getreg("a") == "word", "syntax search yank")
  end)
  case("syntax-eol-exclusive", '"ay Faa', function()
    reset({ "local x = '中文'" }, 1, 13)
    vim.bo.filetype = "lua"
    vim.o.selection = "exclusive"
  end, function()
    check(vim.fn.getreg("a") == "中文", "exclusive EOL/UTF-8 range: " .. vim.fn.getreg("a"))
  end)
  case("syntax-root", '"ay Ff', lua_source, function()
    check(
      vim.fn.getreg("a") == "local word = '中文'\nprint(word)\n",
      "root range at EOF: " .. vim.fn.getreg("a")
    )
  end)
  case("syntax-root-exclusive", '"ay Ff', function()
    lua_source()
    vim.o.selection = "exclusive"
  end, function()
    check(
      vim.fn.getreg("a") == "local word = '中文'\nprint(word)\n",
      "exclusive root range at EOF"
    )
    check(vim.o.selection == "exclusive" and vim.wo.virtualedit == "", "range options leaked")
  end)
end

local function object_source()
  reset({ "xx ((中)) tail" }, 1, 5)
end
case("object-boundary-start", "g[b", object_source, function()
  position(1, 4)
end)
case("object-boundary-count", "2g]b", object_source, function()
  position(1, 10)
end)
case("object-boundary-escape", "g[\27", object_source, function()
  position(1, 5)
end)
case("object-boundary-control-c", "g]", function()
  object_source()
  local boundary = tools.object_boundary
  tools.object_boundary = function(...)
    tools.object_boundary = boundary
    -- Signal after the prefix was consumed, before getcharstr waits for the id.
    continuation("\3")
    return boundary(...)
  end
end, function()
  position(1, 5)
  check(text() == "xx ((中)) tail", "Ctrl-C changed source")
end)

local function finish(ok, message)
  if finished then
    return
  end
  finished = true
  vim.fn.writefile({ (ok and "PASS " or "FAIL ") .. message }, directory .. "/result")
  vim.cmd(ok and "qa!" or "cquit 1")
end
local function next_case()
  index = index + 1
  while
    tests[index]
    and vim.env.MOTION_TOOLS_TEST_FILTER
    and not tests[index].name:find(vim.env.MOTION_TOOLS_TEST_FILTER, 1, true)
  do
    index = index + 1
  end
  if index > #tests then
    check(#errors == 0, "error notifications: " .. table.concat(errors, "\n"))
    finish(true, executed .. " real PTY workflows / " .. assertions .. " assertions")
    return
  end
  executed = executed + 1
  tests[index].setup()
  vim.cmd.redraw()
  vim.fn.writefile({
    index .. ":" .. tests[index].name,
    vim.json.encode(tests[index].input),
    tests[index].wait and "wait" or "done",
  }, directory .. "/stage")
end
vim.keymap.set({ "n", "x" }, "<F12>", function()
  vim.schedule(function()
    local ok, err = xpcall(function()
      check(
        not Session.active and next(View.windows) == nil and not View.prompt_win,
        "jump state leaked"
      )
      check(deferred_failure == nil, deferred_failure)
      tests[index].verify()
      next_case()
    end, debug.traceback)
    if not ok then
      finish(false, tests[index].name .. ": " .. err)
    end
  end)
end)
vim.defer_fn(function()
  local ok, err = pcall(next_case)
  if not ok then
    finish(false, tostring(err))
  end
end, 100)
vim.defer_fn(function()
  finish(false, "timeout at " .. (tests[index] and tests[index].name or "start"))
end, 20000)
