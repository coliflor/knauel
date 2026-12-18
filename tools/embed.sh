#!/bin/sh
set -eu

out=$1
shift

mkdir -p "$(dirname "$out")"

{
	printf '#ifndef KNAUEL_EMBEDDED_LUA_H\n'
	printf '#define KNAUEL_EMBEDDED_LUA_H\n\n'
	printf '#include <stddef.h>\n\n'

	for spec in "$@"; do
		name=${spec%%:*}
		file=${spec#*:}
		printf '/* %s */\n' "$file"
		printf 'static const unsigned char %s[] = {\n' "$name"
		od -An -v -tx1 "$file" | awk '{
			for (i = 1; i <= NF; i++) printf "0x%s,", $i
			printf "\n"
		}'
		printf '0x00\n};\n'
		size=$(wc -c < "$file" | tr -d ' ')
		printf 'static const size_t %s_len = %s;\n\n' "$name" "$size"
	done

	printf '#endif\n'
} > "$out"
