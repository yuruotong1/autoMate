#!/bin/bash
# Read a workspace written by the actual 0.6.0 storage implementation.
set -euo pipefail
cd "$(dirname "$0")/.."
revision=126016cd815fb9a19e0caff1819a5fe6a1c41950
if ! git cat-file -e "$revision^{commit}" 2>/dev/null; then
  git fetch --no-tags --depth=1 origin "$revision"
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/tongmu-upgrade.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/old"
sources=()
for name in WorkReview WorkFields WorkLedger TaskIntent WorkMinutes WorkStore; do
  git show "$revision:mac/$name.swift" > "$stage/old/$name.swift"
  sources+=("mac/$name.swift")
done
cat > "$stage/main.swift" <<'SWIFT'
import Foundation
let url=URL(fileURLWithPath:CommandLine.arguments[1])
let store=WorkStore(url)
var data=try store.load()
if CommandLine.arguments[2]=="seed" {
    let project=WorkProject(name:"标签试验",code:"TM-12")
    try data.setProject(project)
    data.changeTask(WorkTodo(project:project.id,title:"复核报告",owner:"小周",done:true))
    let draft=ProjectDraft(project:project.id,template:UUID(),chapter:UUID(),answers:["验证设计":"重复三次"],completed:1,total:9)
    try data.saveDraft(draft,name:"计划书")
    try store.save(data)
}else{
    precondition(data.projects.count==1 && data.projects[0].code=="TM-12")
    precondition(data.todos.count==1 && data.todos[0].owner=="小周" && data.todos[0].done)
    precondition(data.drafts?.count==1 && data.drafts?.values.first?.answers["验证设计"]=="重复三次")
    precondition(data.drafts?.values.first?.project==data.projects[0].id)
    data.todos[0].title="升级后复核"
    try store.save(data)
    let restored=try WorkStore(url).load()
    precondition(restored.todos[0].title=="升级后复核" && restored.drafts==data.drafts)
    print("PASS 0.6.0 workspace, project, completed task, draft and post-upgrade save")
}
SWIFT
swiftc -swift-version 5 "$stage/old/"*.swift "$stage/main.swift" -o "$stage/seed"
"$stage/seed" "$stage/records.json" seed
swiftc -swift-version 5 "${sources[@]}" "$stage/main.swift" -o "$stage/check"
"$stage/check" "$stage/records.json" verify
