import {readFile} from 'node:fs/promises'
import {createRouter} from './engine.mjs'
import {suggest as decide} from './suggest.mjs'
let pending
export function load(){
 return pending??=createRouter(file=>readFile(new URL('./assets/'+file,import.meta.url)))
}
export async function close(){
 if(pending)await (await pending).close()
 pending=undefined
}
export const suggest=(...args)=>decide(load,...args)
