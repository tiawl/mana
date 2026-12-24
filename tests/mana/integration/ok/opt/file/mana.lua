function run.hello()
   io.stderr:write("WRONG: used mana.lua\n")
end

function build.hello()
   mana.build.add_custom_task(run.hello, nil)
end
