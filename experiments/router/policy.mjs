import {gate} from '../../assist/router/policy.mjs'
export {gate}
export function predict(row,scores){
 const {keyword,rule,allowed}=gate(row)
 const sorted=scores.map((s,i)=>({i,s})).sort((a,b)=>b.s-a.s)
 const semantic=sorted[0].i===2?-1:sorted[0].i
 const margin=sorted[0].s-sorted[1].s
 const needsModel=allowed&&rule<0
 const combined=needsModel&&margin>=0.05&&sorted[0].s>=0.15 ? semantic:rule
 return {keyword,rule,semantic,combined,needsModel,margin}
}
