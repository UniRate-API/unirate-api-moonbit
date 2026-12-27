///|
/// A recording mock transport: always answers `(status, body)`.
struct Recorder {
  urls : Array[String]
  headers : Array[Map[String, String]]
}

///|
fn mock(status : Int32, body : String) -> (@unirate.Client, Recorder) {
  let rec = { urls: [], headers: [], }
  let transport : @unirate.Transport = {
    get: (url, headers) => {
      rec.urls.push(url)
      rec.headers.push(headers)
      (status, body)
    },
  }
  (@unirate.Client::new("test-key", transport~), rec)
}

///|
fn err_of(f : () -> Unit raise) -> String {
  try {
    f()
    "no error"
  } catch {
    @unirate.InvalidRequest(_) => "InvalidRequest"
    @unirate.Authentication(_) => "Authentication"
    @unirate.InvalidCurrency(_) => "InvalidCurrency"
    @unirate.RateLimit(_) => "RateLimit"
    @unirate.Api(s, m) => "Api \{s} \{m}"
    @unirate.Transport(m) => "Transport \{m}"
    e => "other \{e}"
  }
}

///|
async test "get_rate sends key, uppercased codes and required headers" {
  let (c, rec) = mock(200, "{\"rate\": 0.92}")
  let r = c.get_rate("eur", base="usd")
  assert_eq(r, 0.92)
  assert_eq(
    rec.urls[0],
    "https://api.unirateapi.com/api/rates?api_key=test-key&from=USD&to=EUR",
  )
  assert_eq(rec.headers[0].get("Accept"), Some("application/json"))
  assert_eq(
    rec.headers[0].get("User-Agent"),
    Some("unirate-moonbit/\{@unirate.VERSION}"),
  )
}

///|
async test "get_rate accepts string-encoded numbers" {
  let (c, _) = mock(200, "{\"rate\": \"0.79\"}")
  assert_eq(c.get_rate("GBP"), 0.79)
}

///|
async test "get_rates returns the full map for the default base" {
  let (c, rec) = mock(200, "{\"rates\": {\"EUR\": 0.92, \"GBP\": \"0.79\"}}")
  let m = c.get_rates()
  assert_eq(m.get("EUR"), Some(0.92))
  assert_eq(m.get("GBP"), Some(0.79))
  assert_eq(
    rec.urls[0],
    "https://api.unirateapi.com/api/rates?api_key=test-key&from=USD",
  )
}

///|
async test "convert passes amount and parses result" {
  let (c, rec) = mock(200, "{\"result\": 92.5}")
  assert_eq(c.convert("EUR", amount=100.0), 92.5)
  assert_true(rec.urls[0].contains("/api/convert?"))
  assert_true(rec.urls[0].contains("&from=USD&to=EUR&amount=100"))
}

///|
async test "get_supported_currencies returns codes" {
  let (c, rec) = mock(200, "{\"currencies\": [\"USD\", \"EUR\", \"JPY\"]}")
  assert_eq(c.get_supported_currencies(), ["USD", "EUR", "JPY"])
  assert_eq(
    rec.urls[0],
    "https://api.unirateapi.com/api/currencies?api_key=test-key",
  )
}

///|
async test "get_historical_rate reads rate for amount 1 and result otherwise" {
  let (c, rec) = mock(200, "{\"rate\": 0.91}")
  assert_eq(c.get_historical_rate("2024-01-02", "eur"), 0.91)
  assert_true(
    rec.urls[0].contains(
      "/api/historical/rates?api_key=test-key&date=2024-01-02&from=USD&to=EUR&amount=1",
    ),
  )
  let (c2, _) = mock(200, "{\"result\": 91.0}")
  assert_eq(c2.convert_historical(100.0, "usd", "eur", "2024-01-02"), 91.0)
}

///|
async test "get_historical_rates handles rates and results" {
  let (c, _) = mock(200, "{\"rates\": {\"EUR\": 0.91}}")
  assert_eq(c.get_historical_rates("2024-01-02").get("EUR"), Some(0.91))
  let (c2, _) = mock(200, "{\"results\": {\"EUR\": 9.1}}")
  assert_eq(
    c2.get_historical_rates("2024-01-02", amount=10.0).get("EUR"),
    Some(9.1),
  )
}

///|
async test "get_time_series returns the data map and joins currencies" {
  let body =
    #|{"amount":1,"base":"USD","start_date":"2024-01-01","end_date":"2024-01-02",
    #| "total_days":2,"currencies":["EUR","GBP"],
    #| "data":{"2024-01-01":{"EUR":0.92,"GBP":0.79},"2024-01-02":{"EUR":0.93,"GBP":0.78}}}
  let (c, rec) = mock(200, body)
  let ts = c.get_time_series("2024-01-01", "2024-01-02", currencies=[
    "eur", "gbp",
  ])
  assert_eq(ts.length(), 2)
  assert_eq(ts.get("2024-01-02").unwrap().get("GBP"), Some(0.78))
  assert_true(rec.urls[0].contains("&base=USD&amount=1&currencies=EUR%2CGBP"))
}

///|
async test "get_historical_limits parses the typed struct" {
  let body =
    #|{"total_currencies":2,"data_source":"x","currencies":{
    #| "USD":{"earliest_date":"1999-01-01","latest_date":"2026-04-22","total_days":9000,"description":"d"},
    #| "EUR":{"earliest_date":"1999-01-04","latest_date":"2026-04-22","total_days":8990,"description":"d"}}}
  let (c, _) = mock(200, body)
  let l = c.get_historical_limits()
  assert_eq(l.total_currencies, 2)
  assert_eq(
    l.currencies.get("USD"),
    Some({
      earliest_date: "1999-01-01",
      latest_date: "2026-04-22",
      total_days: 9000,
    }),
  )
}

///|
async test "get_vat_rates and get_vat_rate" {
  let all =
    #|{"total_countries":1,"date":"2026-04-22","vat_rates":{
    #| "DE":{"country_code":"DE","country_name":"Germany","vat_rate":19.0}}}
  let (c, _) = mock(200, all)
  assert_eq(c.get_vat_rates().get("DE").unwrap().vat_rate, 19.0)
  let one =
    #|{"country":"DE","vat_data":{"country_code":"DE","country_name":"Germany","vat_rate":19}}
  let (c2, rec) = mock(200, one)
  let de = c2.get_vat_rate("de")
  assert_eq(de, { country_code: "DE", country_name: "Germany", vat_rate: 19.0, })
  assert_true(
    rec.urls[0].has_suffix("/api/vat/rates?api_key=test-key&country=DE"),
  )
}

///|
async test "get_raw forwards format and callback" {
  let (c, rec) = mock(200, "USD,EUR\n")
  let raw = c.get_raw("/api/currencies", [], format="csv", callback="cb")
  assert_eq(raw, "USD,EUR\n")
  assert_true(rec.urls[0].has_suffix("&format=csv&callback=cb"))
}

///|
test "check_status maps every documented status" {
  assert_eq(err_of(() => @unirate.check_status(200, "")), "no error")
  assert_true(
    err_of(() => @unirate.check_status(400, "")).contains("InvalidRequest"),
  )
  assert_true(
    err_of(() => @unirate.check_status(401, "")).contains("Authentication"),
  )
  assert_true(err_of(() => @unirate.check_status(403, "")).contains("403"))
  assert_true(
    err_of(() => @unirate.check_status(404, "")).contains("InvalidCurrency"),
  )
  assert_true(
    err_of(() => @unirate.check_status(429, "")).contains("RateLimit"),
  )
  assert_true(err_of(() => @unirate.check_status(503, "")).contains("503"))
  assert_true(
    err_of(() => @unirate.check_status(418, "teapot")).contains("teapot"),
  )
}

///|
async test "client methods raise typed errors from HTTP status" {
  let (c, _) = mock(401, "{\"error\":\"bad key\"}")
  let r = try {
    let _ = c.get_rate("EUR")
    "no error"
  } catch {
    @unirate.Authentication(_) => "auth"
    e => "other: \{e}"
  }
  assert_eq(r, "auth")
  let (c2, _) = mock(403, "")
  let r2 = try {
    let _ = c2.get_time_series("2024-01-01", "2024-01-02")
    "no error"
  } catch {
    @unirate.Api(403, _) => "pro"
    e => "other: \{e}"
  }
  assert_eq(r2, "pro")
}

///|
async test "malformed or unexpected JSON raises Transport" {
  let (c, _) = mock(200, "<html>not json</html>")
  let r = try {
    let _ = c.get_supported_currencies()
    "no error"
  } catch {
    @unirate.Transport(_) => "transport"
    e => "other: \{e}"
  }
  assert_eq(r, "transport")
  let (c2, _) = mock(200, "{\"rate\": true}")
  let r2 = try {
    let _ = c2.get_rate("EUR")
    "no error"
  } catch {
    @unirate.Transport(_) => "transport"
    e => "other: \{e}"
  }
  assert_eq(r2, "transport")
}

///|
test "encode_component and base_url normalisation" {
  assert_eq(@unirate.encode_component("a b&c=d/é"), "a%20b%26c%3Dd%2F%C3%A9")
  let c = @unirate.Client::new("k&x", base_url="http://localhost:8080/")
  assert_eq(
    c.build_url("/api/rates", [("from", "USD")]),
    "http://localhost:8080/api/rates?api_key=k%26x&from=USD",
  )
}
