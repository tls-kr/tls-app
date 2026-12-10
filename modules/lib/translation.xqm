xquery version "3.1";

(:~
 : Library module for handling translation files.
 :
 : @author Christian Wittern
 : @date 2023-10-23
 ~:)

module namespace ltr="http://hxwd.org/lib/translation";

import module namespace tu="http://hxwd.org/utils" at "../tlsutils.xql";


import module namespace config="http://hxwd.org/config" at "../config.xqm";
import module namespace lmd="http://hxwd.org/lib/metadata" at "metadata.xqm";
import module namespace lu="http://hxwd.org/lib/utils" at "utils.xqm";
import module namespace lrh="http://hxwd.org/lib/render-html" at "render-html.xqm";
import module namespace lv="http://hxwd.org/lib/vault" at "vault.xqm";
import module namespace lus="http://hxwd.org/lib/user-settings" at "user-settings.xqm";
import module namespace lvs="http://hxwd.org/lib/visits" at "visits.xqm";
import module namespace lpm="http://hxwd.org/lib/permissions" at "permissions.xqm";
import module namespace ltp="http://hxwd.org/lib/template" at "template.xqm";
import module namespace dbu="http://exist-db.org/xquery/utility/db" at "../db-utility.xqm";

declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace mf="http://kanripo.org/ns/KRX/Manifest/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

declare variable $ltr:translation-type-labels := map {
 "transl" : "Translation"
 , "notes" : "Research Notes"
 , "comment" : "Comments"
 , "text-notes" : "Notes"
};

declare variable $ltr:tr-map-indices := map{
   "type-label" : 5
 , "lang-label" : 3
 , "name-label" : 2
 , "doc-node" :  1
};

declare function ltr:is-text-notes($trfile as node()?){
$trfile/ancestor-or-self::tei:TEI/@type='text-notes'
};

(: approve a AI request :)
declare function ltr:approve($map as map(*)){
 let $trdoc := collection($config:tls-translation-root)//tei:TEI[@xml:id = $map?trid]
 return
 if ($map?resp = 'DELETE') then 
   xmldb:remove($config:tls-translation-root||'/queue', $map?trid || '.xml')  
 else
   update insert attribute status {'OK'} into $trdoc 
};

declare function ltr:is-ai-translation($trfile as node()?){
 let $doc := $trfile/ancestor-or-self::tei:TEI
 , $uri := base-uri($doc)
 , $ed := string-join($doc//tei:editor/text() , '')

return
if (contains($uri, '/translations/ai/') or 
    contains($uri, '/translations/queue/') or 
    contains($uri, '/translations/by-hand/')) then true() else
false()
};

declare function ltr:get-ai-translation-vendors($textid){
for $a in (collection($config:tls-translation-root||'/ai/')//tei:bibl[@corresp="#"||$textid],
           collection($config:tls-translation-root||'/queue/')//tei:bibl[@corresp="#"||$textid])
let $t := $a/ancestor::tei:TEI
let $v := $t//tei:code[@lang='user-prompt']/@resp/string()
return $v
};

declare function ltr:get-translation-css($trfile as node()){
 let $ai := ltr:is-ai-translation($trfile)
 return 
  if ($ai) then "ai " else ""
};

declare function ltr:get-translation-lang($trfile as node()){
 let $doc := $trfile/ancestor-or-self::tei:TEI
 return 
  $doc//tei:sourceDesc/tei:ab/tei:lang/@xml:lang/string()
};

declare function ltr:get-translation-file($trid as xs:string){
let $user := sm:id()//sm:real/sm:username/text()
let $tru := collection($config:tls-user-root|| $user || "/translations")/tei:TEI[@xml:id=$trid]
, $trc := collection($config:tls-translation-root)//tei:TEI[@xml:id=$trid]
, $rn := collection($config:tls-data-root||"/notes/research")//tei:TEI[@xml:id=$trid]
(: 2026-12-08 - a finished AI translation can share its xml:id with a leftover
   request stub in /queue (the stub is not removed when the result is stored in
   /ai). Callers that take the first hit, e.g. the PDF export (lxp:selection),
   would then select the empty stub and export without any translation.
   List documents that carry translated segments before empty placeholders. :)
, $trc := ($trc[tei:text/tei:body//tei:seg[@corresp]], $trc[not(tei:text/tei:body//tei:seg[@corresp])])
, $trfile := if ($tru) then $tru else if ($trc) then $trc else $rn
return $trfile
};

declare function ltr:is-export-translation($translation as item()?) as xs:boolean {
    if ($translation instance of element(tei:TEI)) then
        $translation/@type = "transl" or
        (not($translation/@type) and
         exists($translation/tei:teiHeader/tei:fileDesc/tei:titleStmt/tei:editor[@role = "translator"]))
    else false()
};

declare function ltr:export-allowed($translation as item()?) as xs:boolean {
    if (not(lu:can-create-translation-file()) or not(ltr:is-export-translation($translation))) then false()
    else
        let $user := string(sm:id()//sm:real/sm:username)
        let $uri := document-uri(root($translation))
        return exists($uri) and sm:has-access($uri, "r") and
            (lmd:get-metadata($translation, "status") = ("1", "2") or
             (starts-with(util:collection-name($translation) || "/",
                          $config:tls-user-root || $user || "/translations/") and
              lpm:is-owner($translation)))
};

declare function ltr:delete-translation($map as map(*)){
let $target := ltr:get-translation-file($map?trid)
return 
 if ($target) then
 xmldb:remove(util:collection-name($target), util:document-name($target))
 else 
   "Translation not found."
};


(: 2023-05-27 - store changes to existing trans file if $trid is not "" :)
declare function ltr:update-translation-file($lang as xs:string, $txtid as xs:string, $translator as xs:string, $trtitle as xs:string, $bibl as xs:string, $vis as xs:string, $copy as xs:string, $type as xs:string, $rel-id as xs:string, $trid as xs:string){
let $user := sm:id()//sm:real/sm:username/text()
let $tru := collection($config:tls-user-root|| $user || "/translations")/tei:TEI[@xml:id=$trid]
, $trc := collection($config:tls-translation-root)//tei:TEI[@xml:id=$trid]
, $trfile := if ($tru) then $tru else $trc
, $fullname := sm:id()//sm:real/sm:fullname/text()
, $buri := document-uri(root($trfile))
, $oldvis := if ($tru) then "option3" else "option1"
,$lg := $config:languages($lang)
,$src:= collection($config:tls-texts-root)//tei:TEI[@xml:id=$txtid]
,$title := lmd:get-metadata-from-catalog($txtid, "title")
,$trx := if (not($translator = "yy")) then $translator else if ($vis = "option3") then $fullname else "TLS Project"
, $titlestmt :=if ($type = "transl") then 
         <titleStmt xmlns="http://www.tei-c.org/ns/1.0">
            {if (string-length($trtitle) > 0) then 
            <title>{$trtitle}</title>
            else
            <title>Translation of {$title} into ({$lg})</title>}
            <editor role="translator">{$trx}</editor>
         </titleStmt>
            else if ($type = "notes") then
         <titleStmt xmlns="http://www.tei-c.org/ns/1.0">
            <title>Research Notes for {$title}</title>
            <editor role="creator">{$trx}</editor>
         </titleStmt>
            else
         <titleStmt xmlns="http://www.tei-c.org/ns/1.0">
            <title>Comments to {$title}</title>
            <editor role="creator">{$trx}</editor>
         </titleStmt>
, $pubstmt := <publicationStmt xmlns="http://www.tei-c.org/ns/1.0">
            <ab>published electronically as part of the TLS project at https://hxwd.org</ab>
            {if ($copy = "option1") then 
            <availability status="1"><ab>This work is in the public domain</ab></availability> 
            else 
             if ($copy = "option2") then
            <availability status="2"><ab>This work has been licensed for use in the TLS</ab></availability> 
            else 
             if ($copy = "option3") then
            <availability status="3">This work has not been licensed for use in the TLS</availability> 
            else
            <availability status="4">The copyright status of this work is unclear</availability> 
            }
         </publicationStmt>
, $srcdesc :=<sourceDesc xmlns="http://www.tei-c.org/ns/1.0">
            {if (not($bibl = "") or not ($trtitle = "")) then 
            <bibl><title>{$trtitle}</title>{$bibl}</bibl> else 
            <p>Created by members of the TLS project</p>}
            
            {if ($type="transl") then 
             <ab>Translation of <bibl corresp="#{$txtid}">
                  <title xml:lang="och">{$title}</title>
                  {if ($src) then () else <ref type="remote" target="https://hxwd.org/krx/textinfo/{$txtid}"/>}
               </bibl> into <lang xml:lang="{$lang}">{$lg}</lang>.</ab>
             else 
             <p>Comments and notes to <bibl corresp="#{$txtid}">
                  <title xml:lang="och">{$title}</title>
               </bibl>{if (string-length($rel-id) > 0) then ("for translation ", <ref target="#{$rel-id}"></ref>) else ()}.</p>
             }
         </sourceDesc>
, $mod := <creation resp="#{$user}"  xmlns="http://www.tei-c.org/ns/1.0">Header modified: <date>{current-dateTime()}</date> by {$user}</creation>
, $doupd := (
    update replace $trfile//tei:titleStmt with $titlestmt,
    update replace $trfile//tei:publicationStmt with $pubstmt,
    update replace $trfile//tei:sourceDesc with $srcdesc,
    update insert $mod into $trfile//tei:profileDesc
    )
, $move := if ($vis = $oldvis) then () else
        let $resource := tokenize($buri, "/")[last()]
        let $src-coll := substring-before($buri,$resource)
        return
        if ($vis = "option3") then 
         let $trg-coll := $config:tls-user-root|| $user || "/translations"
         return
          xmldb:move($src-coll, $trg-coll, $resource) 
        else 
         let $trg-coll := $config:tls-translation-root || "/" || $lang
         return
          xmldb:move($src-coll, $trg-coll, $resource) 
return ($vis, $oldvis, $trid)
};
(: 2025-11-12  positional arguments are repurposed, not all used  :)
declare function ltr:new-ai-translation(
  $lang as xs:string, 
  $txtid as xs:string, 
  $vendor as xs:string, 
(:  $trtitle as xs:string, 
  $vis as xs:string, 
  $copy as xs:string, 
  $type as xs:string, :)
  $task as xs:string,
  $custom-prompt as xs:string
  )  {
  let $cp := if (string-length($custom-prompt) > 0) then 
     <code xmlns="http://www.tei-c.org/ns/1.0" lang="custom-prompt" resp="{$vendor}">{$custom-prompt}</code> else ()
  let $suid := substring(util:uuid(), 1, 8)
  let $user := sm:id()//sm:real/sm:username/text()
  let $trcoll := $config:tls-translation-root || "/queue" 
  let $trcollavailable := ltr:ensure-writable-translation-collection(
      $trcoll,
      ltr:translation-collection-permissions("option2", $user)
  )
  let $tr-target-available := dbu:ensure-collection($config:tls-translation-root || '/ai/' || $lang)
  let $promptfile :=  collection($config:tls-app-interface)//div[@xml:id="ai-prompts"]
  let $vendor-label := $promptfile/div[@vendor=$vendor]/@label/string()
  , $vendor-code := $promptfile/div[@vendor=$vendor]/@short/string()
  , $prompts := ($promptfile/div[@vendor=$vendor])/div[@purpose=$task]   
  , $sysp  := replace($prompts/system-prompt/text(), '\$lang', $config:languages?($lang))
  , $userp := replace($prompts/user-prompt/text(), '\$lang', $config:languages?($lang))
  let $trid := string-join(($txtid, $lang, $vendor-code, $suid), '-')
  let $ltp-map := map{
  'title' : lu:get-title($txtid)
  ,'editor' : $vendor-label
  ,'year' : '2025'
  ,'lang' :  $config:languages?($lang) 
  ,'tr-id' : $trid
  ,'segs-count' : count(lu:get-doc($txtid)//tei:body//tei:seg)
  ,'textid': $txtid
  ,'lang-code' : $lang
  ,'bot' : 'bot'
  ,'creation' : <creation xmlns="http://www.tei-c.org/ns/1.0" resp="#{$user}">Initially created: <date>{current-dateTime()}</date> by {$user}
            <code lang="system-prompt" resp="{$vendor}">{$sysp}</code>
            <code lang="user-prompt" resp="{$vendor}">{$userp}</code>
            {$cp}</creation>
  }
  let $node := collection($config:tls-app-interface)//tei:TEI[@xml:id='ltp--tr-id']
  let $req  := ltp:process-ltp($node, $ltp-map)
  let $doc := doc(xmldb:store($trcollavailable, $trid || ".xml", $req))  
  let $uri := document-uri($doc)
   return
 (
    sm:chmod(xs:anyURI($uri), "rwxrwxr--"),
    sm:chgrp(xs:anyURI($uri), "tls-user")
    , $req
 )

};

declare function ltr:translation-collection-permissions($vis as xs:string, $user as xs:string) as map(*) {
  if ($vis = "option3") then
    map{"owner": $user, "group": "tls-user", "mode": "rwx--x--x"}
  else
    map{"owner": "tls", "group": "tls-user", "mode": "rwxrwxr-x"}
};

declare function ltr:translation-permission-error($collection as xs:string) {
  let $user := sm:id()//sm:real/sm:username/text()
  let $groups := string-join(sm:id()//sm:group/text(), ", ")
  let $perm := try { sm:get-permissions(xs:anyURI($collection))/sm:permission } catch * { () }
  let $details :=
    if ($perm) then
      " owner=" || $perm/@owner || " group=" || $perm/@group || " mode=" || $perm/@mode
    else
      ""
  return
    error(
      xs:QName("ltr:permission-denied"),
      "Write permission is not granted on translation collection " || $collection ||
      " for user " || $user || " (groups: " || $groups || ")." || $details
    )
};

declare function ltr:ensure-writable-translation-collection(
  $collection as xs:string,
  $permissions as map(*)) as xs:string {
  let $available := dbu:ensure-collection($collection, $permissions)
  return
    if (sm:has-access(xs:anyURI($available), "w")) then
      $available
    else
      let $repair := try { dbu:set-permissions($available, $permissions) } catch * { () }
      return
        if (sm:has-access(xs:anyURI($available), "w")) then
          $available
        else
          ltr:translation-permission-error($available)
};

(: 2022-02-21 - moved this from tlsapi to allow non-api use :)
declare function ltr:store-new-translation(
  $lang as xs:string, 
  $txtid as xs:string, 
  $translator as xs:string, 
  $trtitle as xs:string, 
  $bibl as xs:string, 
  $vis as xs:string, 
  $copy as xs:string, 
  $type as xs:string, 
  $rel-id as xs:string)  {
  let $user := sm:id()//sm:real/sm:username/text()
  ,$fullname := sm:id()//sm:real/sm:fullname/text()
  ,$uuid := util:uuid()
  (: 2022-02-21 new option4 == store a Research Note file in /notes/research/ :)
  ,$newid := if ($vis = "option4") then $txtid else $txtid || "-" || $lang || "-" || tokenize($uuid, "-")[1]
  ,$lg := $config:languages($lang)
  ,$title := lmd:get-metadata-from-catalog($txtid, "title")
  ,$txt := collection($config:tls-texts-root)//tei:TEI[@xml:id=$txtid]
   (: we don't want this to happen just when somebody visits a text :)
  ,$cat := if ($vis = "option4") then () else 
    (: 2024-10-31 here we would update the header to mark the availability of a translation, but this does not work for remote files, so we just ignore it for now :)
    try {lmd:checkCat($txt,  "tr-" || $lang) } catch * {()}
  ,$trcoll := if ($vis="option3") then 
      $config:tls-user-root || $user || "/translations" 
    else if ($vis = "option4") then 
      $config:tls-data-root || "/notes/research" 
    else if (contains($translator, 'AI')) then 
      $config:tls-translation-root || "/by-hand/" || $lang
    else if ($copy = ("option3", "option4")) then 
      $config:tls-translation-root || "/non-free/" || $lang
    else     
      $config:tls-translation-root || "/" || $lang
  ,$trcollavailable := ltr:ensure-writable-translation-collection(
   $trcoll,
    ltr:translation-collection-permissions($vis,    $user)
    )
    , $trx := if (not($translator = "yy")) then $translator else if ($vis = "option3") then          $fullname else "TLS Project"
  , $doc := 
    doc(xmldb:store($trcollavailable, $newid || ".xml", 
   <TEI xmlns="http://www.tei-c.org/ns/1.0" xml:id="{$newid}" type="{$type}">
  <teiHeader>
      <fileDesc>
            {if ($type = "transl") then 
         <titleStmt>
            {if (string-length($trtitle) > 0) then 
            <title>{$trtitle}</title>
            else
            <title>Translation of {$title} into ({$lg})</title>}
            <editor role="translator">{$trx}</editor>
         </titleStmt>
            else if ($type = "notes") then
         <titleStmt>
            <title>Research Notes for {$title}</title>
            <editor role="creator">{$trx}</editor>
         </titleStmt>
            else
         <titleStmt>
            <title>Comments to {$title}</title>
            <editor role="creator">{$trx}</editor>
         </titleStmt>
            }
         <publicationStmt>
            <ab>published electronically as part of the TLS project at https://hxwd.org</ab>
            {if ($copy = "option1") then 
            <availability status="1"><ab>This work is in the public domain</ab></availability> 
            else 
             if ($copy = "option2") then
            <availability status="2"><ab>This work has been licensed for use in the TLS</ab></availability> 
            else 
             if ($copy = "option3") then
            <availability status="3">This work has not been licensed for use in the TLS</availability> 
            else
            <availability status="4">The copyright status of this work is unclear</availability> 
            }
         </publicationStmt>
         <sourceDesc>
            {if (not($bibl = "") or not ($trtitle = "")) then 
            <bibl><title>{$trtitle}</title>{$bibl}</bibl> else 
            <p>Created by members of the TLS project</p>}
            
            {if ($type="transl") then 
             <ab>Translation of <bibl corresp="#{$txtid}">
                  <title xml:lang="och">{$title}</title>
                  {if ($txt) then () else <ref type="remote" target="https://hxwd.org/krx/textinfo/{$txtid}"/>}
               </bibl> into <lang xml:lang="{$lang}">{$lg}</lang>.</ab>
             else 
             <p>Comments and notes to <bibl corresp="#{$txtid}">
                  <title xml:lang="och">{$title}</title>
               </bibl>{if (string-length($rel-id) > 0) then ("for translation ", <ref target="#{$rel-id}"></ref>) else ()}.</p>
             }
         </sourceDesc>
      </fileDesc>
     <profileDesc>
        <creation resp="#{$user}">Initially created: <date>{current-dateTime()}</date> by {$user}</creation>
     </profileDesc>
  </teiHeader>
  <text>
      <body>
      {if ($type = "transl") then 
      <div><head>Translated parts</head><p xml:id="{$txtid}-start"></p></div>
      else 
      <div><head>Comments</head><p xml:id="{$txtid}-start"></p></div>
      }
      </body>
  </text>
</TEI>))
return
 let $uri := document-uri($doc)
 return
  if (not($vis="option3")) then 
  (
    sm:chmod(xs:anyURI($uri), "rwxrwxr--"),
(:    sm:chown(xs:anyURI($uri), "tls"),:)
    sm:chgrp(xs:anyURI($uri), "tls-user")
 )
 else (    sm:chmod(xs:anyURI($uri), "rwx------") )
};

declare function ltr:transinfo($trid){
let $trfile := ltr:get-translation-file($trid)
, $segs := $trfile//tei:seg
, $trm := map:merge( for $s in $segs 
           let $resp := replace(normalize-space($s/@resp), "#", "")
           group by $resp
           return 
           map:entry($resp, count($s)))
, $trs := <ul>{for $k in map:keys($trm)         
           let $cnt := $trm?($k)
           order by $cnt descending
           return 
           <li><b class="ml-2">{tu:get-member-name($k)}</b> <span class="ml-2">{$cnt}</span></li>}</ul>
, $genm := map:merge( for $s in $segs 
           let $resp := normalize-space($s/@generatedBy)
           group by $resp
           return 
           map:entry($resp, count($s)))
, $gens := <ul>{for $k in map:keys($genm)         
           let $cnt := $genm?($k)
           order by $cnt descending
           return 
           <li><b class="ml-2">{$k}</b> <span class="ml-2">{$cnt}</span></li>}</ul>
, $first := ltr:get-translation-seg-by-time($trid, true())           
, $last := ltr:get-translation-seg-by-time($trid, false())           
return
<div class="col">{(
  lrh:display-row(map{"col2" : "Title", "col3" : lmd:get-metadata($trfile, "title")})
  ,lrh:display-row(map{"col2" : "Who can see this?", "col3" : if (lpm:all-can-see($trfile)) then 
                                   "Visible to everybody" else 
                                  if (lpm:tls-user-can-see($trfile)) then
                                  "Visible to TLS Project members" else
                                   "Visibily to current user only" })
  ,lrh:display-row(map{"col2" : "Translated Lines", "col3" : count($segs)})
  ,lrh:simple-input-row(map{"col2": "Search translation", "input-id" : "search-tr", "trid" : $trid})
  ,lrh:display-row(map{"col2" : "Translators/Operators", 
                      "col2-tit" : "This shows the person responsible in the system, not necessarily the original translator", 
                      "col3" : $trs})
  ,lrh:display-row(map{"col2" : "Generated By", 
                      "col2-tit" : "This shows who is responsible for the content, especially for AI translations", 
                      "col3" : $gens})
  ,lrh:display-row(map{"col2" : "Oldest line:", "col3" : <a href="textview.html?location={substring($first/@corresp, 2)}">{data($first/@modified)}</a>})
  ,lrh:display-row(map{"col2" : "Most recent line:", "col3" : <a href="textview.html?location={substring($last/@corresp, 2)}">{data($last/@modified)}</a>})
)}</div>
};

declare function ltr:format-translation-label($tr as map(*), $trid as xs:string){
 let $ai-output := ltr:is-ai-translation($tr($trid)[$ltr:tr-map-indices?doc-node])
 let $type := if ($ai-output) then "Output" else $tr($trid)[$ltr:tr-map-indices?type-label]
 let $segcount := lu:seg-count($tr($trid)[$ltr:tr-map-indices?doc-node]//tei:seg)
 let $tr-label :=  if ($type = 'Notes') then $tr($trid)[$ltr:tr-map-indices?doc-node]//tei:editor||" [" ||$segcount || ']'
                   else
                   string-join(($type , " by " , 
                   $tr($trid)[$ltr:tr-map-indices?name-label],  " (" ,
                   $tr($trid)[$ltr:tr-map-indices?lang-label],  ") [", $segcount, ']'))
 return 
 $tr-label
(:$tr($trid)[$ltr:tr-map-indices?type-label]:)
};



declare function ltr:translation-cit-from-id($trid){
let $trfile := ltr:get-translation-file($trid)
return ltr:translation-cit-from-node($trfile)
};

declare function ltr:translation-cit-from-node($node){
let  $title := lmd:get-metadata($node, 'title')
, $resp := lmd:get-metadata($node, 'resp')
, $date := lmd:get-metadata($node, "date")[1]
return
 $resp || "(" || $date || ")" 
};
declare function ltr:render-translation-submenu-xx($textid as xs:string, $slot as xs:string, $trid as xs:string, $tr as map(*)){
};
(:~
 Display a selection menu for translations and commentaries, given the current slot and type
  the value of map $tr is a sequence of five items : root-node of translation, label, language, license code, item type, formated for label
:)
declare function ltr:render-translation-submenu($textid as xs:string, $slot as xs:string, $trid as xs:string, $tr as map(*)){
let $keys := for $k in map:keys($tr)
           let $item-type := $tr($k)[$ltr:tr-map-indices?type-label]
           let $g := try {if (ltr:is-ai-translation($tr($k)[$ltr:tr-map-indices?doc-node])) 
             then 1 else 
             if ($item-type = 'transl') then 0 else -1 } catch * {2}
           group by $g  
           return 
            for $l in $k
             let $date := lmd:get-metadata($tr($l)[$ltr:tr-map-indices?doc-node], "date")[1]
             order by $date ascending
            where not($l = ($trid, "content-id")) 
            return $l
    ,$type := if ($trid and map:contains($tr, $trid)) then $tr($trid)[$ltr:tr-map-indices?type-label] else "Translation"       
 return
 <div id="translation-headerline-{$slot}" class="btn-group" role="group" >
  <button type="button" class="btn btn-secondary" onclick="goto_translation_seg('{$trid}', 'first')" title="Go to first translated line">←</button> 
   <div class="dropdown" id="{$slot}" data-trid="{$trid}">
        {let $label := if ($tr($trid)[$ltr:tr-map-indices?type-label]) then 
                       ltr:format-translation-label($tr, $trid) else "No translation available"
            return
            (<button class="btn btn-secondary dropdown-toggle" type="button" id="ddm-{$slot}" data-toggle="dropdown" aria-haspopup="true" aria-expanded="false">
            {$label}
            </button>,
            if (lpm:can-use-ai() and contains($label, 'Output by AI - Gemini')) then <button type="button" class="btn btn-primary" title="Get translation from AI" onclick="get_tr_for_page('{$slot}', '{$trid}', '{$tr($trid)[$ltr:tr-map-indices?lang-label]}')">AI</button> else ()
            )
         }   
    <div class="dropdown-menu" aria-labelledby="dropdownMenuButton">
        {  for $k at $i in $keys
            return 
         if ($k = "canvas") then 
        <a class="dropdown-item" id="sel{$slot}-{$i}" onclick="get_canvas_for_page('{$slot}', '{$k}')" href="#">Show Canvas</a>
         
        else
         if (starts-with($k, "facs")) then 
        <a class="dropdown-item" id="sel{$slot}-{$i}" onclick="get_facs_for_page('{$slot}', '{$tr($k)[1]}', '{$tr($k)[2]}', '{$tr($k)[3]}')" href="#">Facsimile {$config:wits?($tr($k)[2])}</a>
         
        else
         if ($tr($k)[$ltr:tr-map-indices?type-label] = "Comments") then 
        <a class="dropdown-item" id="sel{$slot}-{$i}" onclick="get_tr_for_page('{$slot}', '{$k}')" href="#">{$tr($k)[$ltr:tr-map-indices?type-label] || " " }  {$tr($k)[$ltr:tr-map-indices?lang-label]}</a>
        else
        let $label := ltr:format-translation-label($tr, $k)
        return
        <a class="dropdown-item" id="sel{$slot}-{$i}" onclick="get_tr_for_page('{$slot}', '{$k}')" href="#">{$label}</a>
        }
        {if (lu:can-create-translation-file()) then
        <a class="dropdown-item" onclick="new_translation('{$slot}')" href="#"> <button class="btn btn-warning" type="button">New translation / comments</button></a>
         else ()
        }
        {if (ltr:export-allowed($tr($trid)[1]) and exists(lu:get-doc($textid))) then
            <button class="dropdown-item" type="button" data-textid="{$textid}" data-trid="{$trid}"
                onclick="open_translation_export(this)">Export translation</button>
         else ()}
        {if (count($keys) = 0) then 
         if (count(map:keys($tr)) > 0) then  
        <a class="dropdown-item disabled" id="sel-no-trans" href="#">No other translation available</a>
        else 
        <a class="dropdown-item disabled" id="sel-no-trans" href="#">No translation available</a>
        else ()
        }
  </div>
  </div>
   <button type="button" class="btn btn-secondary" title="More information" onclick="show_dialog('tr-info-dialog', {{'slot': '{$slot}', 'trid' : '{$trid}'}})">
    <img class="icon"  src="resources/icons/octicons/svg/info.svg"/>
   </button>
   <button type="button" class="btn btn-secondary" onclick="goto_translation_seg('{$trid}', 'last')"  title="Go to last translated line">→</button>
</div>
};

(: don't use, use get-translation- :) 
declare function ltr:get-tr-collections-wrong(){
let $user := sm:id()//sm:real/sm:username/text()
, $t1 := collection($config:tls-user-root || $user || "/translations")
, $t2 := collection($config:tls-translation-root)
, $rn := collection($config:tls-data-root||"/notes/research")
return ($t1, $t2, $rn)
};

declare function ltr:find-translators($textid as xs:string){
let $user := sm:id()//sm:real/sm:username/text()
  (: this is trying to work around a bug in fn:collection 
  TODO: This fails if the user is guest.  Make a guest collection /db/users/guest? No, guest can't access the translation
  :)
  , $t1 := collection($config:tls-user-root || $user || "/translations")//tei:bibl[@corresp="#"||$textid]/ancestor::tei:fileDesc//tei:editor[@role='translator' or @role='creator'] 
  , $t2 := collection($config:tls-translation-root)//tei:bibl[@corresp="#"||$textid]/ancestor::tei:fileDesc//tei:editor[@role='translator' or @role='creator']
  , $rn := collection($config:tls-data-root||"/notes/research")//tei:bibl[@corresp="#"||$textid]/ancestor::tei:fileDesc//tei:editor[@role='translator' or @role='creator']
  , $t3 := if (exists($rn)) then $rn else 
  (: create research notes file if necessary :)
  let $tmp := ltr:store-new-translation("en", $textid, "TLS Project", "Research Notes", "", "option4", "option2", "notes", "") 
  return 
    collection($config:tls-data-root||"/notes/research")//tei:bibl[@corresp="#"||$textid]/ancestor::tei:fileDesc//tei:editor[@role='translator' or @role='creator']   
  return ($t1, $t2, $t3)
};

declare function ltr:get-translation-type($ed as node()){
let $t := $ed/ancestor::tei:TEI
return 
  if ($t/@type) then 
    $ltr:translation-type-labels?($t/@type) 
  else 
   if ($ed[@role="translator"]) then 
     $ltr:translation-type-labels?("transl")
   else
     $ltr:translation-type-labels?("notes")
};
(:  returns a map with translations 
   key is xml:id of translation file
   value is a sequence of five items : root-node of translation, label, language, license code, item type, formated for label
:)

declare function ltr:get-other-translations($map as map(*)){
let $line := $map?line
, $sid := $map?seg
, $slot1-id := $map?slot1
, $textid := tokenize($sid, "_")[1]
, $tr := for $t in ltr:find-translators($textid) return $t/ancestor::tei:TEI
return
<li class="mb-3"><span class="font-weight-bold">Translations of this line:</span>
<ul>
{for $ts in $tr//tei:seg[@corresp="#"||$sid]
let $trid := lmd:get-metadata($ts, "textid")
, $date := lmd:get-metadata($ts, "date")[1]
, $type := $ts/ancestor::tei:TEI/@type/string()
, $ai := ltr:get-translation-css($ts)
where $type = 'transl'
order by $date
return
<li><span class="text-muted">{lmd:get-metadata($ts, "title")} by {lmd:get-metadata($ts, "resp")} ({$date})</span>
<button class="btn badge badge-secondary ml-2" type="button" title="Display this translation in slot 1" onclick="get_tr_for_page('slot1', '{$trid}')" href="#">1</button>
<button class="btn badge badge-secondary ml-2" type="button" title="Display this translation in slot 2" onclick="get_tr_for_page('slot2', '{$trid}')" href="#">2</button>
<p class="{$ai} font-weight-bold">{$ts/text()}</p>
</li>
}
</ul>
</li>
};

declare function ltr:get-translations($textid as xs:string){
let $translators := ltr:find-translators($textid) 
 let $tr := map:merge(
  for $ed in  $translators
   let $t := $ed/ancestor::tei:TEI
   , $tid := data($t/@xml:id)
   , $type := ltr:get-translation-type($ed)
   , $lg := if ($type = "Translation") then
       $t//tei:bibl[@corresp="#"||$textid]/following-sibling::tei:lang/text() 
       else  
       if ($t//tei:bibl[@corresp="#"||$textid]/following-sibling::tei:ref) then 
        let $rel-tr:= substring($t//tei:bibl[@corresp="#"||$textid]/following-sibling::tei:ref/@target, 2) 
        , $this-tr := $translators[ancestor::tei:TEI[@xml:id=$rel-tr]] 
       return
        "to transl. by " || $this-tr/text()
       else "" 
   , $date := lmd:get-metadata($t, "date")[1]
   , $lic := lmd:get-metadata($t, "status")
   , $resp := if ($ed/text()) then replace(($ed/text())[1]=>string-join(''), '\d{4}', '')=>normalize-space() else "anon"
   , $ddate := if ($date < "9999") then " ("||$date||") " else ""
   return
   map:entry($tid, ($t, $resp|| $ddate, if ($lg) then $lg else "en", if ($lic) then try{xs:int($lic)} catch * {3} else 3, $type))   )
   return $tr
};
  
declare function ltr:get-tr-for-page($loc_in as xs:string, $prec as xs:int, $foll as xs:int, $slot as xs:string, $content-id as xs:string){
let $loc := replace($loc_in, "-swl", "")
, $textid := tokenize($loc, "_")[1]
, $edtp := if (contains($content-id, "_")) then xs:boolean(1) else xs:boolean(0)
, $dseg := lu:get-targetsegs($loc, $prec, $foll)
, $ret :=  let $transl := ltr:get-translations($textid),
   $troot := $transl($content-id)[1] 
   return
   map:merge(for $seg in $dseg 
     let $tr := lrh:tr-seg(($troot//tei:seg[@corresp="#"||$seg/@xml:id])[1], map{}) => string-join() (: this will remove the markup :)
     , $lang := ltr:get-translation-lang($troot)
     , $css := ltr:get-translation-css($troot)
      return 
      map:entry("#"||data($seg/@xml:id)||"-"||$slot, (if ($tr) then $tr else "" , 
                                                      if ($lang) then $lang else "" , $css)) )
 return $ret
};
  
declare function ltr:save-att-tr($map as map(*)){
let $att := collection($config:tls-data-root||'/notes')//tls:ann[@xml:id=$map?att_id]
, $tr := <line xmlns="http://hxwd.org/ns/1.0" src="{$map?trid}">{$map?tr}</line>
return
 update replace $att//tls:line with $tr
};

declare function ltr:get-translation-seg($transid as xs:string, $first as xs:boolean){
let $doc := ltr:get-translation-file($transid)
, $segs := $doc//tei:seg
, $firstseg := if ($first) 
               then subsequence(for $s in $segs
                let $id := tu:format-segid($s/@corresp)
                order by $id ascending
                return $s, 1, 1)
               else subsequence(for $s in $segs
                let $id := tu:format-segid($s/@corresp)
                order by $id descending
                return $s, 1, 1)
  return $firstseg
};

declare function ltr:get-translation-seg-by-id($transid as xs:string, $seg-id as xs:string){
let $doc := ltr:get-translation-file($transid)
, $seg := $doc//tei:seg[@corresp='#'||$seg-id]
  return $seg
};

declare function ltr:all-translations-seg-by-id($seg-id as xs:string){
  let $user := sm:id()//sm:real/sm:username/text()
  let $segs :=
    for $t in ($config:tls-translation-root, $config:tls-user-root|| $user || "/translations")
    let $seg := collection($t)//tei:seg[@corresp='#'||$seg-id]
    return $seg
 for $ts in $segs
   let $trid := lmd:get-metadata($ts, "textid")
  , $date := lmd:get-metadata($ts, "date")[1]
  , $type := $ts/ancestor::tei:TEI/@type/string()
 where $type = 'transl'
 order by $date
 return $ts
};


declare function ltr:get-translation-seg-by-time($transid as xs:string, $first as xs:boolean){
let $doc := ltr:get-translation-file($transid)
, $segs := $doc//tei:seg
, $firstseg := if ($first) 
               then subsequence(for $s in $segs
                let $id := xs:dateTime($s/@modified)
                order by $id ascending
                return $s, 1, 1)
               else subsequence(for $s in $segs
                let $id := xs:dateTime($s/@modified)
                order by $id descending
                return $s, 1, 1)
  return $firstseg
};

(: save :)

(:~
 : Save the translation (or comment)
 : 3/11: Get the file from the correct slot!
:)

declare function ltr:save-tr($trid as xs:string, $tr-to-save as xs:string, $lang as xs:string){
let $user := sm:id()//sm:real/sm:username/text()
return
 ltr:save-tr($trid, $tr-to-save, $lang, $user)
};

declare function ltr:save-tr($trid as xs:string, $tr-to-save as xs:string, $lang as xs:string, $user as xs:string){
let $current-user := sm:id()//sm:real/sm:username/text()
let $id := substring-before($trid, '-slot')
,$txtid := tokenize($id, "_")[1]
,$tr := ltr:get-translations($txtid)
,$slot := 'slot' || substring-after($trid, 'slot')
,$content-id := lrh:get-content-id($txtid, $slot, $tr)
,$transl := $tr($content-id)[1]
,$isai := ltr:is-ai-translation($transl)
, $bot := if (starts-with($user, 'bot-')) then $user else 'human'
,$seg := <seg xmlns="http://www.tei-c.org/ns/1.0" corresp="#{$id}" generatedBy="{$bot}" xml:lang="{$lang}" resp="#{$current-user}" modified="{current-dateTime()}">{normalize-space($tr-to-save)}</seg>
,$node := $transl//tei:seg[@corresp="#" || $id]
,$prev-user := substring($node/@resp, 2)
,$targetseg := lu:get-seg($id)
(:,$visit := if ($targetseg) then lvs:record-visit($targetseg) else lvs:record-visit-remote($id, ''):)
return
(:if ($isai) then "Could not save: AI Output can not be updated." else:)
if ($node) then 
  (: if we get a new translation from AI, we want to *replace* only if the previous user is also AI  :)
  if ($user = $prev-user or $current-user = $user ) then 
 (
 update insert attribute modified {current-dateTime()} into $node,
 update insert attribute resp-del {"#" || $user} into $node,
 update insert attribute src-id {$content-id} into $node,
 update insert $node into (lv:get-crypt-file("trans")//tei:div/tei:p[last()])[1],
(: The return values are wrong: update always returns the empty sequence :)
 if (update replace $node[1] with $seg) then () else "Success. Updated translation." 
) else ()
else 
if ($transl//tei:p[@xml:id=concat($txtid, "-start")]) then 
  update insert $seg  into $transl//tei:p[@xml:id=concat($txtid, "-start")] 
else
if ($transl) then
 (: mostly for existing translations.  Here we simple append it to the very end. :)
 update insert $seg  into ($transl//tei:p[last()])[1]
else "Could not save translation.  Please create a translation file first."
};


declare function ltr:reload-selector($map as map(*)){
 let $group := sm:id()//sm:group
 let $slot := $map?slot
 ,$textid := tokenize($map?location, "_")[1]
 ,$tr := ltr:get-translations($textid)
 ,$s := if ("tls-test" = $group) then  session:set-attribute($textid || "-" || $slot, $map?content-id) else lus:settings-save-slot($slot,$textid, $map?content-id)
 return
 ltr:render-translation-submenu($textid, $slot, $map?content-id, $tr)
};

declare function local:highlight($string, $query){
let $r  := analyze-string($string, $query)
for $m in $r/fn:*
return
 if (local-name($m) = 'non-match') then $m/text()
 else <mark>{$m/text()}</mark>
};

declare function ltr:search-translation($map as map(*)){
 let $user := sm:id()//sm:real/sm:username/text()
, $dataroot := ltr:get-translation-file($map?trid)
, $start := if ($map?start) then xs:int($map?start) else 1
, $count := if ($map?count) then xs:int($map?count) else 25
, $w:= if (string-length($map?query) > 0) then $dataroot//tei:seg[contains(. , $map?query)] else $dataroot//tei:seg[string-length(.) > 0]
, $m := subsequence($w, $start, $count) 
, $res := 
for $tr at $pos in $m
let $segid := substring($tr/@corresp, 2)
, $loc := try {xs:int((tokenize($segid, "_")[3] => tokenize("-"))[1])} catch * {0}
, $seg := collection($config:tls-texts-root)//tei:seg[@xml:id=$segid]
, $line := try {lrh:proc-seg($seg, map{"punc" : true()}) } catch * {$seg/text()} 
, $title := lmd:get-metadata($seg, 'head')
, $trtext := if (string-length($map?query) > 0 and  matches($map?query, "^[A-Za-z]*$")) then local:highlight(string-join($tr/text()), $map?query) else string-join($tr/text())
return
<div class="row table-striped">
<div class="col-sm-2">({$pos + $start - 1}) <a href="textview.html?location={$segid}{if ($map?type='remote')then '&amp;mode=remote'else()}" class="font-weight-bold">{$title, $loc}</a></div>
<div class="col-sm-3"><span data-target="{$segid}" data-toggle="popover">{$line}</span></div>
<div class="col-sm-7"><span>{$trtext}</span></div>
</div>
return
($res
, if (count($w) >  $count) then  
let $nav :=
 for $i at $pos in (
     1, 
     if ($start - $count > 0) then $start - $count else -1, 
     if (($start + $count) < count($w)) then ($start + $count) else -1, 
     ((count($w) idiv $count) * $count)  )
 return
  if ($i = -1) then () else 
  <button type="button" class="btn btn-primary" title="{$config:navmap?($pos)[2]}" onclick="do_tr_search('search-tr', '{$map?trid}', '{$i}', '{$count}')">{$config:navmap?($pos)[1]}</button> 
return
<div class="row">
<div class="col-sm-2">Total {count($w)}</div>
<div class="col-sm-3">{$nav}</div>
</div>
else ()
)

};
