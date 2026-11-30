local M = {}

local function run(cmd, cwd)
  local ok, result = pcall(function()
    return vim.system(cmd, { cwd = cwd, text = true }):wait(3000)
  end)
  if ok and result.code == 0 then
    return vim.trim(result.stdout or "")
  end
end

local function from_home(home)
  if not home or home == "" then
    return
  end
  home = vim.uv.fs_realpath(home) or home
  local bin = home .. "/bin/java"
  if vim.fn.executable(bin) ~= 1 or vim.fn.executable(home .. "/bin/javac") ~= 1 then
    return
  end

  local version
  local ok, lines = pcall(vim.fn.readfile, home .. "/release")
  if ok then
    for _, line in ipairs(lines) do
      version = line:match('^JAVA_VERSION="([^"]+)"')
      if version then
        break
      end
    end
  end
  if not version then
    local result = vim.system({ bin, "-version" }, { text = true }):wait(3000)
    if result.code == 0 then
      version = ((result.stderr or "") .. (result.stdout or "")):match('version%s+"([^"]+)"')
    end
  end
  local major = version and tonumber(version:match("^1%.(%d+)") or version:match("^(%d+)"))
  if not major then
    return
  end

  local compliance = major <= 8 and ("1." .. major) or tostring(major)
  return { home = home, bin = bin, version = version, major = major, compliance = compliance }
end

-- Resolve a versao do projeto sem alterar o ambiente global do Neovim.
function M.project_jdk(root)
  local mise = vim.fn.exepath("mise")
  if mise ~= "" then
    local jdk = from_home(run({ mise, "where", "java" }, root))
    if jdk then
      return jdk
    end
  end

  local jdk = from_home(vim.env.JAVA_HOME)
  if jdk then
    return jdk
  end

  local bin = vim.fn.exepath("java")
  local real = bin ~= "" and vim.uv.fs_realpath(bin)
  return real and from_home(vim.fs.dirname(vim.fs.dirname(real))) or nil
end

-- O JDK que executa as ferramentas Eclipse pode ser mais novo que o do projeto.
-- Use a dependencia OpenJDK do Homebrew, sem fixar versao ou diretorio de usuario.
function M.toolchain()
  local brew = vim.fn.exepath("brew")
  if brew == "" then
    return
  end
  local openjdk = run({ brew, "--prefix", "openjdk" })
  local jdtls = run({ brew, "--prefix", "jdtls" })
  if not openjdk or openjdk == "" or not jdtls or jdtls == "" then
    return
  end

  local jdk = from_home(openjdk .. "/libexec") or from_home(openjdk .. "/libexec/openjdk.jdk/Contents/Home")
  local launcher = jdtls .. "/bin/jdtls"
  local plugins = jdtls .. "/libexec/plugins"
  if jdk and vim.fn.executable(launcher) == 1 and vim.fn.isdirectory(plugins) == 1 then
    return { jdk = jdk, jdtls = launcher, classpath = plugins .. "/*" }
  end
end

return M
