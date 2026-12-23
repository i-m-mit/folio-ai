import {renderNatural} from './neural.js';

// Keep native inference and its memory lifetime separate from the web server.
process.once('message',async ({chapter,voices,base})=>{
  try{
    const audio=await renderNatural(chapter,voices,base,turn=>process.send({turn}));
    process.send({audio},()=>process.disconnect());
  }catch(error){
    process.send({error:error.message.slice(0,250)},()=>process.disconnect());
  }
});
