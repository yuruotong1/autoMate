import Foundation

// Parse explicit personal requests locally. The same rules serve typed input,
// final voice transcripts and the task tab. Never parse a model's response.
struct TaskIntent {
    var title:String
    var due:Date?
    var needsTime=false
    var duplicateKey:String

    private static func number(_ s:String)->Int? {
        if let n=Int(s){return n}
        let digits:[Character:Int]=["零":0,"〇":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        if s.count==1,let c=s.first,c != "十" {return digits[c]}
        let pair=s.split(separator:"十",omittingEmptySubsequences:false)
        if pair.count==2,pair.allSatisfy({$0.count<=1}) {
            let tens=pair[0].first.flatMap{digits[$0]} ?? 1
            let units=pair[1].first.flatMap{digits[$0]} ?? 0
            return 10*tens+units
        }
        return nil
    }
    private static func match(_ pattern:String,_ input:String)->[String]? {
        guard let regex=try? NSRegularExpression(pattern:pattern),
              let found=regex.firstMatch(in:input,range:NSRange(input.startIndex...,in:input)) else{return nil}
        return (0..<found.numberOfRanges).map{i in
            guard let r=Range(found.range(at:i),in:input) else{return ""}
            return String(input[r])
        }
    }

    private static let numberPattern="[0-9零〇一二两三四五六七八九十]{1,3}"
    private static let dayPattern="今天|明天|后天|今晚|明晚|今早|明早|(?:本周|这周|下周|周|星期)[一二三四五六日天]|[0-9]{4}[-年/][0-9]{1,2}[-月/][0-9]{1,2}日?"
    private static let periodPattern="凌晨|早上|上午|中午|下午|晚上|傍晚"
    private static let clockPattern="("+numberPattern+")(?:点钟?|时|:)(半|一刻|三刻|"+numberPattern+"分?)?"
    private static let unitPattern="("+numberPattern+"|半)(秒钟|秒|分钟|小时|天)之?后"
    private static let trim=CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",，、:：。!！"))
    private static let command="(?:请)?(?:帮我|给我)?(?:提醒我|提醒一下我|记个?待办|记一?下|记住|跟进一下|跟踪一下|盯着|添加待办|新增待办|待办[:：])"

    static func parse(_ raw:String,quick:Bool=false,now:Date=Date(),calendar:Calendar = .current)->TaskIntent? {
        let input=raw.precomposedStringWithCompatibilityMapping.trimmingCharacters(in:trim)
        guard !input.isEmpty,input.count<=600 else{return nil}
        let original=input.replacingOccurrences(of:#"(?<=[0-9一二两三四五六七八九十半])\s+(?=年|月|日|点|时|分钟|秒|小时|分)"#,with:"",options:.regularExpression)
        var body=original
        var commandText=""
        let prefix="(?:在)?(?:(?:\(dayPattern))?\\s*(?:\(periodPattern))?\\s*(?:\(clockPattern))?|\(unitPattern))"
        if let start=match("^("+prefix+"[ ,，]*)?("+command+")",body) {
            commandText=start.last ?? ""
            let rest=String(body.dropFirst(start[0].count)).trimmingCharacters(in:trim)
            body=(start[1].trimmingCharacters(in:trim)+" "+rest).trimmingCharacters(in:trim)
        }else if !quick {return nil}
        if body.hasPrefix("在"),match("^在(?:"+dayPattern+"|"+periodPattern+"|"+numberPattern+"(?:点|时|:|秒|分钟|小时))",body) != nil {
            body.removeFirst()
        }
        guard !body.isEmpty else{return TaskIntent(title:"",needsTime:true,duplicateKey:original)}
        var result=TaskIntent(title:body,needsTime:commandText.contains("提醒"),duplicateKey:WorkReview.clean(original))
        // Preserve ambiguous requests verbatim with no invented notification time.
        if ["每周","每天","每月","每年","工作日","或者","改到","改为","之前","提前"].contains(where:body.contains) {
            result.needsTime=true
            return result
        }
        func scheduled(_ matched:String,_ date:Date?)->TaskIntent {
            let title=String(body.dropFirst(matched.count)).trimmingCharacters(in:trim)
            if title.isEmpty && date != nil {result.title="";result.needsTime=true;return result}
            guard let date,date>now else{
                result.needsTime=true;return result
            }
            result.title=title;result.due=date;result.needsTime=false
            return result
        }
        if let after=match("^"+unitPattern,body) {
            if after[1]=="半" {return scheduled(after[0],after[2]=="小时" ? now.addingTimeInterval(1800):nil)}
            let unit:Calendar.Component=after[2].hasPrefix("秒") ? .second:after[2]=="分钟" ? .minute:after[2]=="小时" ? .hour:.day
            return scheduled(after[0],number(after[1]).flatMap{calendar.date(byAdding:unit,value:$0,to:now)})
        }
        guard let full=match("^("+dayPattern+")?\\s*("+periodPattern+")?\\s*(?:"+clockPattern+")?",body),
              !full[0].trimmingCharacters(in:.whitespaces).isEmpty else{return result}
        let day=full[1],period=full[2]
        var date=now
        if let offset=["今天":0,"明天":1,"后天":2,"今晚":0,"明晚":1,"今早":0,"明早":1][day] {
            date=calendar.date(byAdding:.day,value:offset,to:now) ?? now
        }else if day.contains("周") || day.contains("星期"),let weekday=day.last,let n=Array("一二三四五六日天").firstIndex(of:weekday) {
            let target=min(6,n)
            let today=(calendar.component(.weekday,from:now)+5)%7
            var offset=target-today
            if day.hasPrefix("下") || (offset<0 && !day.hasPrefix("本") && !day.hasPrefix("这")) {offset+=7}
            date=calendar.date(byAdding:.day,value:offset,to:now) ?? now
        }else if !day.isEmpty {
            guard let exact=WorkLedger.parseDate(day) else{return scheduled("",nil)}
            date=exact
        }
        let minutes=full[4].replacingOccurrences(of:"分",with:"")
        let minute=["半":30,"一刻":15,"三刻":45,"":0][minutes] ?? number(minutes) ?? -1
        let bareDay=period.isEmpty && !day.hasSuffix("晚") && !day.hasSuffix("早") && !day.isEmpty
        var hour=number(full[3]) ?? (bareDay ? 17:-1)
        let remainder=String(body.dropFirst(full[0].count)).trimmingCharacters(in:trim)
        guard (0...23).contains(hour),(0...59).contains(minute),
              !full[0].hasSuffix(":"),!remainder.hasPrefix("点"),!remainder.hasPrefix(":"),!remainder.hasPrefix("半"),
              match("^(?:[0-9]+(?:[:点时分月日]|个?小时)|"+periodPattern+"|"+dayPattern+"|"+unitPattern+")",remainder)==nil
              else{return scheduled("",nil)}
        if ["下午","傍晚","晚上"].contains(period) || day.hasSuffix("晚") {
            guard hour != 0,hour != 12 else{return scheduled("",nil)}
            if hour<12 {hour+=12}
        }else if period=="中午" && (1...3).contains(hour) {hour+=12}
        else if period=="凌晨" && hour==12 {hour=0}
        else if (["上午","早上","凌晨"].contains(period) || day.hasSuffix("早")) && hour>12 {return scheduled("",nil)}
        var parts=calendar.dateComponents([.year,.month,.day],from:date)
        parts.hour=hour;parts.minute=minute
        guard let when=calendar.date(from:parts),calendar.component(.hour,from:when)==hour else{return scheduled("",nil)}
        return scheduled(full[0],when)
    }
}
