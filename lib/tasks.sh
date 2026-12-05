# Tasks are the "- [ ] ..." lines inside unencrypted notes.
task_raw() { find "$DATA/notes" -name '*.md' -exec grep -Hn '^- \[ \] .' {} + 2>/dev/null | grep -v '## Follow-up' | sort; }
task_list() { local o; o=$(task_raw | sed "s|^$DATA/notes/||" | awk '{t=$0;sub(/^[^:]*:[^:]*:/,"",t); if(!(t in s))o[++n]=t; s[t]=$0} END{for(i=1;i<=n;i++)print s[o[i]]}'); echo "${o:-No open tasks.}"; }
task_done() {
  local l f n text; local a=()
  while IFS= read -r l; do a[${#a[@]}]="$l"; done < <(task_raw)
  [ ${#a[@]} -gt 0 ] || { echo "No open tasks."; return 0; }
  choose "${a[@]}" || return 0
  text=${PICK#*:*:}
  # Close the same task everywhere, including follow-up copies.
  while IFS= read -r f; do
    T="$text" awk '$0==ENVIRON["T"]{sub(/^- \[ \]/,"- [x]")}{print}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  done < <(find "$DATA/notes" -name '*.md')
  echo "Done."
}
