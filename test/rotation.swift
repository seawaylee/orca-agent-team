import Foundation
@main enum RotationCheck {
    static func main() {
        func row(_ id:Int,_ who:Int,_ state:String="working",_ pending:Bool=false,_ stamp:String="1")->Task {
            Task(id:id,stamp:stamp,who:who,title:"",project:"test",state:state,since:0,
                 pending:pending,signal:1,snoozed:false,outcome:"")
        }
        var r=Rotation()
        let work=[row(1,0),row(2,0),row(3,3)]
        func next(_ time:Double,_ tasks:[Task],_ id:Int?,_ frozen:Bool=false) {
            r.select(tasks,now:time,every:6,frozen:frozen)
            precondition(r.current?.id==id,"at \(time)")
        }
        next(0,work,1)
        next(5,work,1)
        next(6,work,3)
        next(12,work,2)
        let queue=[row(4,1,"waiting",true),row(5,2,"done",true)]+work
        next(14,queue,2,true)
        next(15,queue,4)
        next(21,queue,4)
        next(23,queue,5)
        next(31,queue,3)
        precondition(r.announcement==nil)
        next(32,[],nil)
        next(33,[row(6,2,"waiting")],6)
        next(34,[row(7,3,"done")],7)
        r=Rotation()
        r.pin(2)
        next(0,work,2)
        next(40,work,2)
        next(42,queue,4)
        next(50,queue,5)
        next(58,queue,2)
        next(59,[row(2,0,"done",true)]+[work[0]],2)
        precondition(r.pinned==nil)
        next(67,[row(2,0,"done",true)]+[work[0]],1)
        next(73,[row(2,0,"done",true),work[0]],1)
        next(85,[row(2,0,"done",true),work[0]],1)
        r=Rotation()
        let withDSH=[row(1,0),row(2,0),row(3,4)]
        next(0,withDSH,1)
        next(6,withDSH,3)
        next(12,withDSH,2)
        next(13,[row(3,4,"blocked",true),work[0]],3)
        next(21,[row(3,4,"done",true,"2"),work[0]],3)
        next(29,[row(3,4,"done",true,"2"),work[0]],1)
        print("rotation: OK")
    }
}
