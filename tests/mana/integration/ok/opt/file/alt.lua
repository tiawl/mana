-- Loaded explicitly via -f / --file.
function build:hello()
    io.stderr:write("Hello from -f file\n")
end
