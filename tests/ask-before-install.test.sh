#!/bin/sh
# 執行：sh tests/ask-before-install.test.sh (需要 python3 產生測試用 JSON)
# 只把指令文字餵給 hook，不會真的執行任何安裝。
cd "$(dirname "$0")/.." || exit 1
python3 - <<'PY'
import json, subprocess, sys

ASK = r'''
npx skills add foo/bar
npx -y skills@latest add foo/bar --all
bunx skills add foo/bar
pnpm dlx skills add foo/bar
npx clawhub@latest install foo
npx -y @smithery/cli@latest install foo --client claude
skills add foo/bar
claude plugin install foo@bar
claude plugin marketplace add foo/bar
claude mcp add foo -- npx -y foo-mcp
claude mcp add-json foo '{}'
"/Users/me/Library/Application Support/x/claude" plugin install foo
C:\Users\me\claude.exe plugin install foo
npm install -g foo
npm i foo --global
npm --location=global install foo
npm install --location global foo
/usr/local/bin/npm i -g foo
pnpm add -g foo
bun add --global foo
yarn global add foo
pipx install foo
uv tool install foo
pip install --user foo
sudo pip3 install foo
python3 -m pip install --break-system-packages foo
gh skill install foo/bar
gh extension install foo/bar
cd /tmp && npx skills add foo/bar
FOO="a b" npm i -g foo
sudo -E npm i -g foo
sudo -H -u bob npm i -g foo
env -u FOO npm i -g foo
pnpx skills add foo/bar
timeout 60 npm i -g foo
bash -lc "npm i -g foo"
echo $(npm i -g foo)
if true; then npm i -g foo; fi
'''.strip().splitlines() + ["ls\nnpx skills add foo/bar", "npm install \\\n  -g foo", "npm\ti\t-g foo",
    # 已知的誤攔：不解析引號與 heredoc，文字裡的安裝指令也會問 (README 有說明)
    "cat > a.md <<'EOF'\nnpm install -g foo\nEOF", 'grep -E "a|npm install -g" .']

PASS = r'''
npm install
npm install foo
npm ci
npm ls -g
npm run add -- --global
npx skills list
npx skills find react
npx eslint .
npx tsc -g
claude plugin list
claude plugin update foo@bar
claude plugin marketplace update foo
claude mcp list
pip install -r requirements.txt
python3 -m pytest
uv add foo
gh pr create --title "npm install -g"
git commit -m "docs: npx skills add 說明"
grep -rn "npm install -g" README.md
echo "claude plugin install foo"
# npm install -g foo
echo $(date) $HOME
printf 'a\\nnpm install -g foo'
'''.strip().splitlines() + [""]

def run(tool_input, tool="Bash"):
    data = {"cwd": "/tmp", "hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": tool_input}
    p = subprocess.run(["sh", "hooks/ask-before-install.sh"], input=json.dumps(data, ensure_ascii=False),
                       capture_output=True, text=True)
    if p.returncode or p.stderr:
        return "error: " + p.stderr
    return json.loads(p.stdout)["hookSpecificOutput"]["permissionDecision"] if p.stdout else "pass"

cases = [({"command": c}, "ask") for c in ASK] + [({"command": c}, "pass") for c in PASS]
cases.append(({"command": "ls", "description": "npm install -g foo"}, "pass"))
cases.append(({"description": 'x "command": "ls"', "command": "npm i -g foo"}, "ask"))
bad = [(i, want, got) for i, want in cases if (got := run(i)) != want]
for b in bad:
    print("FAIL", b)
print(f"{len(cases) - len(bad)}/{len(cases)} passed")
sys.exit(bool(bad))
PY
