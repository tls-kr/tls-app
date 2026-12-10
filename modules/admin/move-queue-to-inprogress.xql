xquery version "3.1";
(:import module namespace dbu="http://exist-db.org/xquery/utility/db" at "/db/apps/tls-app/modules/db-utility.xqm";:)
declare variable $local:perm := map{"owner" : "tls", "group":"tls-user", "mode":"rwxrwxr--"};

let $q := '/queue/'
let $w := '/in-progress'
for $d in collection('/db/apps/tls-data/translations'||$q) 
let $r := base-uri($d)
, $c := substring-before($r, $q)
, $f := substring-after($r, $q)
(:, $db := dbu:ensure-collection($c|| '/ai/en/', $local:perm):)
return xmldb:move($c||$q , $c||$w ,  $f)
