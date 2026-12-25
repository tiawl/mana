-- Shared type documentation / placeholder tables used across resource modules.
-- In Lua these are just comments / empty tables for documentation purposes.
-- Extend the shapes as you add more options; old call sites remain compatible.

-- Filters
-- Engine expects a JSON object of the form:
-- { "key": ["value1", "value2"], ... }
-- We keep it as a plain table and let the request layer encode it.

-- ListOptions
--   all: boolean?
--   limit: integer?
--   size: boolean?
--   filters: {string:{string}}?

-- PruneOptions
--   filters: {string:{string}}?

-- Labels
--   [string]: string

-- HostConfig subset that is commonly needed. Expand as required.
--   Binds: {string}?
--   PortBindings: {string:{{HostIp: string, HostPort: string}}}?
--   NetworkMode: string?
--   RestartPolicy: {Name: string, MaximumRetryCount: integer?}?
--   AutoRemove: boolean?
--   Privileged: boolean?
--   Memory: integer?
--   NanoCpus: integer?
--   -- add more fields from the Engine API as needed

-- NetworkingConfig
--   EndpointsConfig: {string:{
--      IPAMConfig: {IPv4Address: string?, IPv6Address: string?}?,
--      Links: {string}?,
--      Aliases: {string}?,
--   }}?

return {}
