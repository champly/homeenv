return {
	{
		"aznhe21/actions-preview.nvim",
		keys = {
			{
				"<leader>ca",
				function()
					require("actions-preview").code_actions()
				end,
				mode = { "n" },
				desc = "Code Action Preview",
			},
		},
		opts = {
			backend = { "snacks" },
			snacks = {
				layout = { preset = "dropdown" },
			},
		},
	},
}
