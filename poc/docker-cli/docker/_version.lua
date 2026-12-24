-- Single source of truth for the Docker Engine API version used by the library.

local M = {}

-- Bump this when you want to target a newer Engine API.
-- Format must be "vMAJOR.MINOR" (mana requirement).
M.API_VERSION = "v1.56"

-- Default API version string for documentation / error messages.
M.DEFAULT_API_VERSION = M.API_VERSION

return M
