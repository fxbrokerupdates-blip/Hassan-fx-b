"use client";
import Image from "next/image";
import {useState,type ReactNode} from "react";
import {safeCardImage} from "@/lib/home-card-policy";
export function CardArtwork({src,fallback,width,height,className,children}:{src?:string;fallback?:string;width:number;height:number;className?:string;children?:ReactNode}){
  const [failed,setFailed]=useState<string[]>([]);
  const selected=[src,fallback].find(s=>s && safeCardImage(s) && !failed.includes(s));
  if(!selected) return children??null;
  return <Image src={selected} alt="" width={width} height={height} className={className} onError={()=>setFailed(previous=>previous.includes(selected)?previous:[...previous,selected])}/>;
}
