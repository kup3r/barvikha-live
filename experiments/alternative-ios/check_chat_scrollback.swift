import Foundation
var checks=0
func check(_ value:Bool,_ description:String) {
    precondition(value,description);checks+=1
}
let old=(1...240).map{"строка \($0)"}
let next=Array(old.dropFirst(2))+["новая A","новая B"]
let length:(String)->Int={$0.utf16.count}
check(BarvikhaChatScrollback.window(old+["новая"]).count==240,"bounded")
check(BarvikhaChatScrollback.window(old+["новая"]).last=="новая","newest")
check(BarvikhaChatScrollback.removedPrefix(old,next,displayLength:length)==length(old[0])+length(old[1])+2,"rolling anchor")
check(BarvikhaChatScrollback.removedPrefix(["текст"],["текст","ещё"],displayLength:length)==0,"append")
check(BarvikhaChatScrollback.removedPrefix(old,[],displayLength:length)==nil,"clear")
check(BarvikhaChatScrollback.removedPrefix(["old"],["different"],displayLength:length)==nil,"replacement")
check(BarvikhaChatScrollback.removedPrefix(["🙂","строка"],["строка","потом"],displayLength:length)==3,"UTF16")
check(BarvikhaChatScrollback.followsNewest(distance:12) && !BarvikhaChatScrollback.followsNewest(distance:95),"follow near latest")
let recents=BarvikhaChatRecents()
for draft in ["/alogin","/login private","/register pass","/changepassword","/unknown","/gps 123456","/call 555555","/setpass text","/pm игрок слова","/stats trailing","Пароль кот спит","код обычная фраза","вот секрет семьи","токен для входа","token two words","мой адрес email@test.invalid","промокод 123456","проверь https://example.invalid","singleword","012345","key is words"] {
    recents.record(draft,channel:.ordinary)
}
check(recents.entries.isEmpty,"secrets not collected")
for channel in [BarvikhaChatChannel.family,.admin,.vip,.work] {recents.record("Просто приватный текст",channel:channel)}
check(recents.entries.isEmpty,"private channels not collected")
recents.record(" Привет всем! ",channel:.ordinary)
recents.record(" /STATS ",channel:.shout)
recents.record("Я уже на месте",channel:.nrp)
check(recents.entries.map(\.draft)==["Я уже на месте","/stats","Привет всем!"],"newest drafts first")
check(recents.entries[0].channel == .nrp && recents.entries[1].channel == .ordinary,"channels")
recents.record("Привет всем!",channel:.ordinary)
check(recents.entries.count==3 && recents.entries.first?.draft=="Привет всем!","deduplicate")
recents.record("Привет всем!",channel:.shout)
check(recents.entries.count==4 && recents.entries.first?.channel == .shout,"distinct channels")
for suffix in "абвгдежзийклмноп" {recents.record("Тестовое сообщение "+String(suffix),channel:.ordinary)}
check(recents.entries.count==12,"bounded recent list")
recents.clear()
check(recents.entries.isEmpty,"disconnect wipes recents")
print("Chat scrollback and recents checks passed: \(checks)")
