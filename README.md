# UniRate API client for MoonBit

Official MoonBit client for the [UniRate API](https://unirateapi.com): free, real-time currency exchange rates for 170+ currencies, currency conversion, historical rates and time series, and VAT rates by country.

- No dependencies outside `moonbitlang/core`. HTTP goes through `moonbitlang/core/async/http`.
- Typed errors for every documented status (400, 401, 403, 404, 429, 503).
- The HTTP transport is injectable, so you can unit-test code that uses the client without network access.

Get a free API key at **[unirateapi.com](https://unirateapi.com)**.

## Install

```bash
moon add rob-unirateapi/unirate
```

Then import it in your package's `moon.pkg`:

```
import {
  "rob-unirateapi/unirate",
}
```

The default transport needs the **native** target (`moon run --target native`), because `moonbitlang/core/async/http` is native-only for client requests.

## Quick start

```moonbit
async fn main {
  let client = @unirate.Client::new("YOUR_API_KEY")

  // 1 USD -> EUR
  let eur = client.get_rate("EUR")
  println("1 USD = \{eur} EUR")

  // Convert 100 EUR to JPY
  let yen = client.convert("JPY", amount=100.0, base="EUR")
  println("100 EUR = \{yen} JPY")

  // Every supported currency code
  let codes = client.get_supported_currencies()
  println("\{codes.length()} currencies")
}
```

A runnable version is in [`examples/basic`](examples/basic/main.mbt):

```bash
UNIRATE_API_KEY=... moon run --target native examples/basic
```

## API

| Method | Endpoint | Returns |
|---|---|---|
| `get_rate(to, base?="USD")` | `/api/rates` | `Double` |
| `get_rates(base?="USD")` | `/api/rates` | `Map[String, Double]` |
| `convert(to, amount?=1.0, base?="USD")` | `/api/convert` | `Double` |
| `get_supported_currencies()` | `/api/currencies` | `Array[String]` |
| `get_historical_rate(date, to, amount?=1.0, base?="USD")` * | `/api/historical/rates` | `Double` |
| `get_historical_rates(date, amount?=1.0, base?="USD")` * | `/api/historical/rates` | `Map[String, Double]` |
| `convert_historical(amount, base, to, date)` * | `/api/historical/rates` | `Double` |
| `get_time_series(start_date, end_date, amount?, base?, currencies?)` * | `/api/historical/timeseries` | `Map[String, Map[String, Double]]` (date → code → rate) |
| `get_historical_limits()` * | `/api/historical/limits` | `HistoricalLimits` |
| `get_vat_rates()` | `/api/vat/rates` | `Map[String, VatRate]` |
| `get_vat_rate(country)` | `/api/vat/rates?country=` | `VatRate` |
| `get_raw(path, params, format?, callback?)` | any | raw body (`xml`, `csv`, `tsv`, JSONP) |

\* Historical endpoints need a [Pro plan](https://unirateapi.com) and raise `Api(403, _)` on the free tier.

Currency and country codes are upper-cased before they are sent. Dates use `YYYY-MM-DD`.

`Client::new(api_key, base_url?, timeout_ms?=30000, transport?)` creates a client.

## Error handling

All methods raise `UnirateError`:

| Error | When |
|---|---|
| `InvalidRequest(msg)` | HTTP 400, e.g. a malformed date |
| `Authentication(msg)` | HTTP 401, missing or invalid API key |
| `InvalidCurrency(msg)` | HTTP 404, unknown currency or no data |
| `RateLimit(msg)` | HTTP 429 |
| `Api(status, msg)` | 403 (Pro plan required), 503 and any other status |
| `Transport(msg)` | network error, timeout, or an unreadable response |

```moonbit
let rate = try {
  client.get_rate("EUR")
} catch {
  @unirate.Authentication(_) => abort("check your UniRate API key")
  @unirate.RateLimit(_) => 0.0
  e => raise e
}
```

## Testing your own code

Pass a `Transport` to answer requests without the network:

```moonbit
let fake : @unirate.Transport = { get: (_url, _headers) => (200, "{\"rate\": 0.92}") }
let client = @unirate.Client::new("test", transport=fake)
```

This package's own suite runs the same way: `moon test --target native` runs the mock tests offline. Set `UNIRATE_API_KEY` to also run the live tests, which only touch free-tier endpoints.

## Rate limits

The free plan has a monthly request quota. Cache rates where you can: they update throughout the day, not on every request. See [unirateapi.com](https://unirateapi.com) for plan limits.

## Related clients

UniRate has official clients for [Python](https://github.com/UniRate-API/unirate-api-python), [JavaScript/TypeScript](https://github.com/UniRate-API/unirate-api-nodejs), [Go](https://github.com/UniRate-API/unirate-api-go), [Rust](https://github.com/UniRate-API/unirate-api-rust), [Java](https://github.com/UniRate-API/unirate-api-java), [Swift](https://github.com/UniRate-API/unirate-api-swift), [PHP](https://github.com/UniRate-API/unirate-api-php), [Ruby](https://github.com/UniRate-API/unirate-api-ruby), [.NET](https://github.com/UniRate-API/unirate-api-dotnet) and more: see [unirateapi.com](https://unirateapi.com).

## License

MIT. See [LICENSE](LICENSE).
