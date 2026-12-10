xquery version "3.1";
module namespace api = "http://example.org/api";

import module namespace lu="http://hxwd.org/lib/utils" at "/db/apps/tls-app/modules/lib/utils.xqm";
declare namespace tls = "http://hxwd.org/ns/1.0";
declare namespace tei= "http://www.tei-c.org/ns/1.0";


declare
  %rest:GET
  %rest:path("/get-paths/{$user}/{$id}")
  %rest:produces("text/plain")
function api:hello($user as xs:string, $id as xs:string) {
let $doc-path := base-uri(lu:get-doc($id))
let $trid := doc('/db/users/'||$user||'/settings.xml')//tls:section[@type="slot-config"]/tls:item[@textid=$id and @slot='slot1']/@content/string()
, $tr-path := base-uri(collection('/db/apps/tls-data/translations')//tei:TEI[@xml:id=$trid])
return ($doc-path, $tr-path)

};
