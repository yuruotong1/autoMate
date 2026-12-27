// A real edit can be as small as one digit. Only ignore a narrow vertical
// change after the exact previous page returns (caret on, off, on).
export class LiveFrames {
  constructor(width){this.width=width}
  change(data,now=performance.now()){
    if(!this.last){this.last=data;return true}
    const shape=this.compare(this.last,data)
    if(shape==='same')return false
    const blink=shape==='bar'&&now-this.transition<1600&&this.other&&this.compare(this.other,data)==='same'
    this.transition=now
    this.other=shape==='bar'?this.last:null
    this.last=data
    return !blink
  }
  compare(a,b){
    let count=0,left=this.width,right=-1,top=Infinity,bottom=0,peak=0
    for(let i=0;i<a.length;i+=4){
      const delta=Math.abs(a[i]+a[i+1]+a[i+2]-b[i]-b[i+1]-b[i+2])
      if(delta<54)continue
      count++
      peak=Math.max(peak,delta)
      const x=(i/4)%this.width,y=Math.floor(i/4/this.width)
      left=Math.min(left,x);right=Math.max(right,x)
      top=Math.min(top,y);bottom=y
      if(count>=5&&(right-left>1||bottom-top>23))return 'edit'
    }
    if(count<4 || (count===4&&peak<168))return 'same'
    return right-left<=1&&bottom-top>=3&&bottom-top<=23&&count>=bottom-top?'bar':'edit'
  }
}
