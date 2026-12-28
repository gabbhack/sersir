# Dagon links type parameters, private types and builtins with no declaration
# in the HTML. Keep their labels and reject broken links in our own prose.
function target(file, ref, dir) {
  if (ref ~ /^#/) return file ref
  dir = file
  sub(/[^/]+$/, "", dir)
  while (sub(/^\.\.\//, "", ref)) sub(/[^/]+\/$/, "", dir)
  return dir ref
}
{
  sub(/<meta>/, "<meta charset=\"utf-8\">")
  if (FILENAME ~ /^std\//) sub(/<small>[^<]*\/std\//, "<small>std/")
  page[FILENAME] = page[FILENAME] $0 ORS
  present[FILENAME] = 1
  n = split($0, parts, / id="/)
  for (i = 2; i <= n; ++i) {
    sub(/".*/, "", parts[i])
    present[FILENAME "#" parts[i]] = 1
  }
}
END {
  for (file in page) {
    n = split(page[file], parts, "<a ")
    printf "%s", parts[1] > file
    for (i = 2; i <= n; ++i) {
      link = parts[i]
      ref = link
      sub(/^[^>]*href="/, "", ref)
      sub(/".*/, "", ref)
      if (ref ~ /^(https?:|mailto:)/ || target(file, ref) in present) {
        printf "<a %s", link > file
      } else if (link ~ /^class="typeref"/ || file ~ /^std\//) {
        sub(/^[^>]+>/, "", link)
        sub(/<\/a>/, "", link)
        printf "%s", link > file
      } else {
        print "Broken documentation link: " file " -> " ref > "/dev/stderr"
        exit 1
      }
    }
    close(file)
  }
}
