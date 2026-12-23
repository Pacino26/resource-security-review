#!/bin/sh
# PreToolUse hook：Claude 要執行的指令看起來是在安裝 skill、plugin、MCP server
# 或全域套件時，回傳 "ask" 讓使用者確認；其他指令不輸出任何東西，照原本的權限流程走。
# 只讀 stdin 的指令文字來比對，不執行它、不連網、不寫檔。
# 這是提醒，不是安全邊界：換個寫法 (變數、腳本檔、別名) 就認不出來。

LC_ALL=C awk '
function is_verb(w) { return w ~ /^(install|i|add|a)$/ }

# 看一段單一指令是不是安裝；是就回傳 1
function is_install(seg,    n, t, i, w, prog, args, nw, words, flags, sudo) {
  sudo = 0
  while (1) {
    sub(/^[ \t\r]+/, "", seg)
    if (seg ~ /^sudo[ \t]/) sudo = 1
    # 去掉不影響「實際跑哪支程式」的開頭
    if (sub(/^(sudo|env|command|exec|time|nohup)([ \t]+(-[A-Za-z]*u[ \t]+[^ \t]+|-[^ \t]+))*[ \t]+/, "", seg)) continue
    if (sub(/^timeout([ \t]+-[^ \t]+)*[ \t]+[0-9.]+[smhd]?[ \t]+/, "", seg)) continue
    if (sub(/^(then|do|else|if|while|!|[{])[ \t]+/, "", seg)) continue
    if (sub(/^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\047[^\047]*\047|[^ \t"\047]*)[ \t]+/, "", seg)) continue
    if (sub(/^([^ \t]*\/)?(ba|z|da)?sh[ \t]+(-[^ \t]+[ \t]+)*-[a-z]*c[ \t]+["\047]?/, "", seg)) continue
    break
  }

  # 程式名稱：路徑可能帶引號與空格，只留檔名
  if (match(seg, /^"[^"]*"/) || match(seg, /^\047[^\047]*\047/)) prog = substr(seg, 2, RLENGTH - 2)
  else { match(seg, /^[^ \t]*/); prog = substr(seg, 1, RLENGTH) }
  args = substr(seg, RLENGTH + 1)
  sub(/^.*[\/\\]/, "", prog)
  prog = tolower(prog)
  sub(/\.(exe|cmd|ps1)$/, "", prog)

  gsub(/["\047)}\r]/, "", args)
  n = split(args, t, /[ \t]+/)
  nw = 0; flags = " "
  for (i = 1; i <= n; i++) {
    if (t[i] == "") continue
    if (t[i] ~ /^-/) flags = flags t[i] " "
    else words[++nw] = t[i]
  }

  # skill / MCP 安裝工具，直接執行或透過 npx 類工具執行
  if (prog ~ /^(skills|clawhub)$/) return is_verb(words[1])
  if (prog ~ /^(npx|pnpx|bunx|npm|pnpm|yarn|bun)$/)
    for (i = 1; i < nw; i++)
      if (words[i] ~ /^(skills|clawhub|@smithery\/cli)(@.*)?$/ && is_verb(words[i + 1])) return 1

  if (prog == "claude") {
    if (words[1] ~ /^plugins?$/)
      return words[2] ~ /^(install|i)$/ || (words[2] == "marketplace" && words[3] == "add")
    return words[1] == "mcp" && words[2] ~ /^add/
  }
  if (prog == "gh") return words[1] ~ /^(skills?|extensions?|ext)$/ && words[2] == "install"

  # 全域套件
  if (prog ~ /^(npm|pnpm|bun)$/) {
    if (words[1] == "run") return 0
    if (flags !~ / (-g|--global|--location=global) / && !(flags ~ / --location / && args ~ /--location[ \t]+global/)) return 0
    for (i = 1; i <= nw; i++) if (is_verb(words[i])) return 1
    return 0
  }
  if (prog == "yarn") return words[1] == "global" && words[2] == "add"
  if (prog == "pipx") return words[1] == "install"
  if (prog == "uv" && words[1] == "tool") return words[2] == "install"
  if (prog ~ /^pip[0-9.]*$/) return words[1] == "install" && (sudo || flags ~ / (--user|--break-system-packages) /)
  if (prog ~ /^(python[0-9.]*|py)$/ && flags ~ / -m /)
    return words[1] == "pip" && words[2] == "install" && (sudo || flags ~ / (--user|--break-system-packages) /)
  return 0
}

{ json = json $0 "\n" }

END {
  # 只取 tool_input.command，不看 description
  if (!match(json, /"command"[ \t\n]*:[ \t\n]*"([^"\\]|\\.)*"/)) exit
  cmd = substr(json, RSTART, RLENGTH)
  sub(/^"command"[ \t\n]*:[ \t\n]*"/, "", cmd)
  sub(/"$/, "", cmd)

  # 還原 JSON 跳脫；先把 \\ 換成暫代字元，避免跟 \n 混在一起
  gsub(/\\\\/, "\001", cmd)
  gsub(/\\n/, "\n", cmd)
  gsub(/\\[rt]/, " ", cmd)
  gsub(/\\"/, "\"", cmd)
  gsub(/\001[ ]*\n/, " ", cmd)   # 行尾反斜線接續下一行
  gsub(/\001/, "\\", cmd)

  n = split(cmd, segs, /[\n;&|(`]/)
  for (k = 1; k <= n; k++) if (is_install(segs[k])) {
    print "{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"ask\",\"permissionDecisionReason\":\"這個指令看起來會安裝 skill、plugin、MCP server 或全域套件。還沒評估過的話，先不要同意，請 Claude 用 resource-security-review 評估來源，看過報告再決定。\"}}"
    exit
  }
}
'
