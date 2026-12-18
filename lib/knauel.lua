local f        = require "lib.file"
local native   = require "knauel.native"

local knauel = {}

local function line_of(text, pos)
	 local _, count = string.gsub(string.sub(text, 1, pos - 1), "\n", "")
	 return count + 1
end

-- Finds the corresponding tokens in file
function knauel.insert_tokens(text)
	 local token = "\n#%+begin_src\n"
	 local t = {}; local x = 1; local y = 1; local i = -1
	 while x ~= nil and y ~= nil  do
			x, y  = text:find(token, y)
			table.insert(t, {token, x, y})
			i = i + 1;
			if token == "\n#%+begin_src\n" then
				 token = "\n#%+end_src\n"
			else
				 token = "\n#%+begin_src\n"
			end
	 end
	 table.remove(t)
	 return t, i
end

-- Returns the name of the file written next to the config file.
function knauel.destination_name(filename)
	 return f.filename(filename) or filename
end

-- Returns the full destination path for a block filename.
function knauel.destination_path(filename, config_path)
	 return f.dirname(config_path) .. knauel.destination_name(filename)
end

-- extract text and put it in a separate table
function knauel.extract_data(t, t_total, text)
	 local x=1; local files = {}
	 local z, y
	 local block = 0
	 for i=1, t_total, 2 do
			block = block + 1
			local block_line = line_of(text, t[x][2] + 1)
			local filename
			if string.sub(text, t[x][3]+1, t[x][3]+2) == "[[" then
				 z, y = text:find("]]", t[x][3]+3)
				 if z == nil or y == nil then
						return nil, string.format(
							 "block %d (line %d): unterminated filename, missing ']]'",
							 block, block_line)
				 end
				 if y > t[x+1][2]-1 then
						return nil, string.format(
							 "block %d (line %d): filename is not closed before #+end_src",
							 block, block_line)
				 end
				 filename = string.sub(text, t[x][3]+3, z-1)
				 if filename == "" then
						return nil, string.format(
							 "block %d (line %d): empty filename",
							 block, block_line)
				 end
			else
				 return nil, string.format(
						"block %d (line %d): missing filename [[...]]",
						block, block_line)
			end
			local next_char = string.sub(text, y+1, y+1)
			if next_char ~= "\n" then
				 return nil, string.format(
						"block %d (line %d): filename must be followed by a newline",
						block, block_line)
			end
			local content = string.sub(text, y+2, t[x+1][2]-1)
			table.insert(files, { filename, content})
			x = x + 2
	 end

	 return files
end

-- write config files into disc
function knauel.write_files(t_total, files, path, args)

	 local ok = true
	 local f_total = t_total/2
	 for i=1, f_total, 1 do
			local target = files[i][1]
			local file2 = knauel.destination_name(target)
			local filename = f.dirname(path) .. file2
			f.write(filename, files[i][2])
			io.write("file created: ".. filename .."\n")
			if  args.link == true and file2 ~= target then
				 local linked, err = native.symlink(filename, target)
				 if linked then
						io.write("link: ".. target .."\n\n")
				 else
						io.stderr:write("error: could not link " .. target ..
							 ": " .. tostring(err) .. "\n")
						ok = false
				 end
			end
	 end
	 return ok
end

-- clean files and links
function knauel.clean_files(t_total, files, path, args)

	 local ok = true
	 local f_total = t_total/2
	 for i=1, f_total, 1 do
			local target = files[i][1]
			local file2 = knauel.destination_name(target)
			local filename = f.dirname(path) .. file2
			local removed, err = native.unlink(filename)
			if removed then
				 io.write("file deleted: ".. filename .."\n")
			else
				 io.stderr:write("error: could not delete " .. filename ..
						": " .. tostring(err) .. "\n")
				 ok = false
			end
			if args.link == true and file2 ~= target then
				 local unlinked, unlink_err = native.unlink(target)
				 if unlinked then
						io.write("link: ".. target .."\n\n")
				 else
						io.stderr:write("error: could not unlink " .. target ..
							 ": " .. tostring(unlink_err) .. "\n")
						ok = false
				 end
			end
	 end
	 return ok
end

-- Finds all blocks between start and end tags.
function knauel.parse_text_blocks(text, startTag, endTag)
	 local blocks = {}
	 local pos = 1
	 while true do
			local startPos, endPos = string.find(text, startTag, pos)
			if not startPos then
				 break
			end

			local contentStart = endPos + 1
			local endStart, endEnd = string.find(text, endTag, contentStart)
			if not endStart then
				 return nil, string.format(
						"code block at line %d is missing its closing tag",
						line_of(text, startPos + 1))
			end

			table.insert(blocks, string.sub(text, contentStart, endStart - 1))
			pos = endEnd
	 end
	 return blocks
end

function knauel.parse_text_between_tags(text, startTag, endTag)
	 local startPos, endPos = string.find(text, startTag)
	 if not startPos then
			return ""
	 end

	 startPos = endPos + 1 -- exclude the start tag itself

	 endPos, _ = string.find(text, endTag, startPos)
	 if not endPos then
			return ""
	 end

	 return string.sub(text, startPos, endPos - 1)
end


return knauel
