(:

 :)
xquery version "3.0";

import module namespace file="http://exist-db.org/xquery/file" at "java:org.exist.xquery.modules.file.FileModule";
 
declare function local:format-output($output) {
    if ($output//file:update or $output//file:error) then
        <table>
            <tr>
                <th>Collection</th>
                <th>Resource</th>
                <th>Error</th>
            </tr>
        {
            for $update in $output//file:update
            return
               <tr>
                    <td>{$update/@collection/string()}</td>
                    <td>{$update/@name/string()}</td>
                    <td>{$update/file:error/string()}</td>
                </tr>,
            for $error in $output//file:error
            return
               <tr>
                    <td colspan="3">{$error/string()}</td>
                </tr>
        }
        </table>
    else
        <p>All resources are up to date.</p>
};

let $serverbase := "/data/sync/"
let $tls-data := file:sync("/db/apps/tls-data", $serverbase || "tls-data-land", xs:dateTime("2018-01-01T19:51:15.425+09:00"))
,$tls-app := file:sync("/db/apps/tls-app", $serverbase || "tls-app", xs:dateTime("2018-01-01T19:51:15.425+09:00"))
,$tls-text := file:sync("/db/apps/tls-texts", $serverbase || "tls-texts-land", xs:dateTime("2018-01-01T19:51:15.425+09:00"))
return
    local:format-output(($tls-data, $tls-app, $tls-text))
