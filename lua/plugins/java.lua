return {
  { import = "lazyvim.plugins.extras.lang.java" },

  -- Impede o mason-lspconfig de gerenciar o jdtls (usamos o do Homebrew)
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        jdtls = {
          mason = false,
        },
      },
    },
  },

  -- java-debug-adapter e java-test continuam via Mason normalmente
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      opts.ensure_installed = opts.ensure_installed or {}
      for _, pkg in ipairs({ "java-debug-adapter", "java-test" }) do
        if not vim.tbl_contains(opts.ensure_installed, pkg) then
          table.insert(opts.ensure_installed, pkg)
        end
      end
    end,
  },

  -- JDK do projeto via mise/JAVA_HOME/PATH; ferramentas via OpenJDK do Homebrew
  {
    "mfussenegger/nvim-jdtls",
    opts = function(_, opts)
      local java = require("config.java")
      local tools = java.toolchain()
      if not tools then
        vim.notify("JDTLS/OpenJDK do Homebrew nao encontrados", vim.log.levels.ERROR)
        return
      end

      local function project_jdk(bufnr)
        local fname = vim.api.nvim_buf_get_name(bufnr)
        local root = opts.root_dir(fname) or vim.fs.dirname(fname) or vim.fn.getcwd()
        local jdk = java.project_jdk(root)
        if not jdk then
          vim.notify("Nenhum JDK valido encontrado para " .. root, vim.log.levels.ERROR)
        end
        return jdk
      end

      local cmd = { tools.jdtls, "--java-executable", tools.jdk.bin }
      local lombok_jar = vim.fn.stdpath("data") .. "/lombok.jar"
      local uv = vim.uv or vim.loop

      if uv.fs_stat(lombok_jar) then
        table.insert(cmd, "--jvm-arg=-javaagent:" .. lombok_jar)
      end

      local function fix_missing_semicolons(bufnr)
        local diagnostics = vim.diagnostic.get(bufnr)

        for _, diagnostic in ipairs(diagnostics) do
          if diagnostic.source == "Java" and diagnostic.message:find('insert ";"', 1, true) then
            local line = vim.api.nvim_buf_get_lines(bufnr, diagnostic.lnum, diagnostic.lnum + 1, false)[1]

            if line and not line:match(";%s*$") then
              vim.api.nvim_buf_set_lines(bufnr, diagnostic.lnum, diagnostic.lnum + 1, false, { line .. ";" })
            end
          end
        end
      end

      local function organize_imports(bufnr)
        local client = vim.lsp.get_clients({ bufnr = bufnr, name = "jdtls" })[1]
        if not client then
          return
        end

        local params = vim.lsp.util.make_range_params(0, client.offset_encoding)
        params.context = { diagnostics = {} }

        local response = client:request_sync("java/organizeImports", params, 3000, bufnr)
        if response and response.result then
          vim.lsp.util.apply_workspace_edit(response.result, client.offset_encoding)
        end
      end

      local function format_java(bufnr)
        local jdk = project_jdk(bufnr)
        if not jdk then
          return
        end
        local formatter = vim.fn.stdpath("config") .. "/tools/JavaFormatter.java"

        local source = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n")
        local result = vim.system({
          tools.jdk.bin,
          "-cp",
          tools.classpath,
          formatter,
          jdk.compliance,
        }, {
          stdin = source,
          text = true,
        }):wait()

        if result.code ~= 0 then
          vim.notify(
            "Falha ao formatar Java: " .. (result.stderr or "erro desconhecido"),
            vim.log.levels.ERROR
          )
          return
        end

        if not result.stdout or result.stdout == "" or result.stdout == source then
          return
        end

        local formatted = vim.split(result.stdout:gsub("\r\n", "\n"), "\n", { plain = true })
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, formatted)
      end

      local group = vim.api.nvim_create_augroup("java_save_actions", { clear = true })
      vim.api.nvim_create_autocmd("BufWritePre", {
        group = group,
        pattern = "*.java",
        callback = function(event)
          fix_missing_semicolons(event.buf)
          organize_imports(event.buf)
          format_java(event.buf)
        end,
      })

      opts.cmd = cmd
      -- LazyVim chama este hook ao anexar o JDTLS a cada projeto.
      opts.jdtls = function(config)
        local jdk = project_jdk(0)
        if not jdk then
          return config
        end
        config.cmd_env = vim.tbl_extend("force", config.cmd_env or {}, { JAVA_HOME = jdk.home })
        config.settings = vim.tbl_deep_extend("force", config.settings or {}, {
          java = {
            configuration = {
              runtimes = {
                {
                  name = "JavaSE-" .. jdk.compliance,
                  path = jdk.home,
                  default = true,
                },
              },
            },
          },
        })
        return config
      end
    end,
  },
}
