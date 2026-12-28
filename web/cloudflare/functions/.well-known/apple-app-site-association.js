export async function onRequest() {
  const aasa = {
    "applinks": {
      "apps": [],
      "details": [
        {
          "appID": "ZKQ5264RUS.com.recitequran.app",
          "paths": ["/m/*", "/[0-9][0-9][0-9][0-9][0-9]"],
          "components": [
            {
              "/": "/m/*",
              "comment": "Meeting link with a prefix"
            },
            {
              "/": "/[0-9][0-9][0-9][0-9][0-9]",
              "comment": "Meeting link with only the 5-digit code"
            }
          ]
        }
      ]
    }
  };

  return new Response(JSON.stringify(aasa), {
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Cache-Control": "public, max-age=86400"
    }
  });
}

