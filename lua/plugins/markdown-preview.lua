return {
  {
    "iamcco/markdown-preview.nvim",
    ft = { "markdown" },
    cmd = {
      "MarkdownPreview",
      "MarkdownPreviewStop",
      "MarkdownPreviewToggle",
    },
    -- The plugin's helper pins the binary download to its app version (v0.0.1),
    -- which no longer has a matching macOS release asset. Let the installer
    -- resolve the latest release instead.
    build = "cd app && ./install.sh",
    keys = {
      {
        "<leader>cp",
        "<cmd>MarkdownPreviewToggle<cr>",
        ft = "markdown",
        desc = "Markdown Preview",
      },
    },
  },
}
