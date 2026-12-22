-- Two concurrent custom tasks share a mutex around a global string write.
-- Both should complete successfully (exit 0).

message = "bye"

function build:hello()
    local accessMessage = mana.build.add_mutex()

    local hello_world = mana.build.add_custom_task(function(self, build_data)
        accessMessage:lock()
        io.stderr:write(message .. "\n")
        accessMessage:unlock()
        return {
            hello = "world"
        }
    end, nil)

    local bye_world = mana.build.add_custom_task(function(self, build_data)
        accessMessage:lock()
        io.stderr:write(message .. "\n")
        accessMessage:unlock()
        return {
            bye = "world"
        }
    end, nil)
end
