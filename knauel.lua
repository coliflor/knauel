local argparse = require "lib.argparse"
--local h        = require "lib.helper"
local f        = require "lib.file"
local k        = require "lib.knauel"

local parser   = argparse()
   :name "knauel"
   :description [[
  The purpose of this script is to write all your config files in a single
  centralized file and the program will create the separated
  files making it simpler to share your setups or configure several small files.

  It utilizes the emacs org-mode tags \n#%+begin_src\n and \n#%+end_src\n .
  Unlike org-mode this tags don't support parameters and begin and end with a
  line break.

  You can run your own custom functions to alter the file before its parsed by
  creating a code block \n#%+begin_code\n and \n#%+end_code\n and putting your
  lua function inside those tags, the code can alter the global variable “file”
  to the desired output. See the example code_execution.org

]]
   :epilog "  Author: beemo.ceniza@gmail.com"

local default_dir = os.getenv("HOME").."/.knauel/"
parser:option("-c --config", "Config file. ", default_dir.."knauel.org")
local version = "version v 0.1.9"
parser:flag("-v --version", version)
parser:flag("-r --remove", "clean files and links if -l is set")
parser:flag("-l --link", "links the created files to their paths")
parser:flag("-f --force", "overwrite files with duplicate destination paths")
local args     = parser:parse()

local path  = args.config

if  args.version == true then
	 io.write(version .. "\n")
	 os.exit()
end

-- Check if file exists, if not fall back to default file
if (f.file_exists(path)) == false then
	 io.stderr:write("error: file " .. path .. " not found.\n")
	 io.stderr:write("warning: fall back to default file.\n")

	 path = os.getenv("HOME") .. "/.knauel/knauel.org"
	 io.stderr:write(path.."\n")
	 if (f.file_exists(path)) == false then
			io.stderr:write("error: file " .. path .. " not found.\n")
			os.exit(1)
	 end
end

-- Read file
file = f.readall(path)

function execute_string_function(str)
	 local fn, err = loadstring(str)
	 if fn == nil then
			error(err)
	 else
			return fn()
	 end
end

local code_blocks, code_err = k.parse_text_blocks(
	 file, "\n#%+begin_code\n", "\n#%+end_code\n")
if not code_blocks then
	 io.stderr:write("error: " .. code_err .. "\n")
	 os.exit(1)
end
for _, code in ipairs(code_blocks) do
	 if code ~= "" then
			--io.write(code)
			io.write("code block found! executing code\n")
			local fn = execute_string_function(code)
			io.write(fn())
	 end
end

local t, t_total = k.insert_tokens(file)

if t_total == 0 then
	 io.stderr:write("error: no valid tokens found \n")
	 os.exit(1)
end

if t_total % 2  ~= 0 then
	 io.stderr:write("error: missing a closure token\n")
	 os.exit(1)
end
local files, extract_err = k.extract_data(t, t_total, file)
if not files then
	 io.stderr:write("error: " .. extract_err .. "\n")
	 os.exit(1)
end

local seen = {}
local duplicate
for i = 1, #files do
	 local destination = k.destination_path(files[i][1], path)
	 if seen[destination] then
			duplicate = destination
	 else
			seen[destination] = true
	 end
end

if duplicate then
	 if args.force == true then
			io.stderr:write("warning: there are duplicate destination filenames; " ..
				 "later blocks will overwrite earlier ones\n")
	 else
			io.stderr:write("error: duplicate destination filename: " ..
				 duplicate .. "\n")
			io.stderr:write("use --force to overwrite duplicate destination files\n")
			os.exit(1)
	 end
end

local ok
if args.remove == true then
	 ok = k.clean_files(t_total, files, path, args)
else
	 ok = k.write_files(t_total, files, path, args)
end
if not ok then
	 os.exit(1)
end
