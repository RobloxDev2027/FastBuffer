import re
names="Vector2 Vector3 Vector2int16 Vector3int16 UDim UDim2 Color3 CFrame Ray Rect Region3int16 NumberRange NumberSequence NumberSequenceKeypoint ColorSequence ColorSequenceKeypoint BrickColor Enum".split()
pre='local R = require("@lune/roblox")\n'+''.join(f'local {x} = R.{x}\n' for x in names)
s=open('Studio.luau').read()
for version in ['V26','V27','FastBuffer']:
 t=pre+'local F = (function()\n'+open(version+'.luau').read()+'\nend)()\nlocal task = {wait=function() end}\n'
 bench=s[s.index('local CALLS'):s.index('print("========== FASTBUFFER')]+s[s.index('suite("Spatial benchmark setup"'):]
 open('Spatial'+version+'.luau','w').write(t+bench)
 if version!='FastBuffer':continue
 test=s[s.index('local CALLS'):s.index('print("========== SPEED')]
 test=test.replace('local F = require(script.Parent.FastBuffer)','')
 open('Suite.luau','w').write(t+'''local Random = {new=function(seed)
 math.randomseed(seed)
 return {NextInteger=function(_,a,b) return math.random(a,b) end,NextNumber=function(_,a,b) return (a or 0)+math.random()*((b or 1)-(a or 0)) end}
end}
'''+test+'\nprint("RESULT",passed,failed)\n')
