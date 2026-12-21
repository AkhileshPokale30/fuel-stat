# Brand prices and missing Nayara pumps — 21 December 2026

The previous build attached the same general city reference to every company.
That was misleading for independently priced brands. General city references now
apply only to recognised IndianOil, BPCL and HPCL pumps and remain explicitly
indicative. Shell has a separate reader for its own published regular-fuel rates.
Nayara/Essar, Jio-bp/Reliance and unknown brands retain unavailable prices unless
an actual business-catalogue price is supplied. No premium, surcharge, tax
multiplier or cross-brand substitution is invented.

## Shell source checked live

[Shell India's pricing page](https://www.shell.in/shell-fuels/fuel-pricing-in-india.html)
is rendered from an AEM content model. Its public `.model.json` links to a changing
`india-price-update.xlsx` asset. The app discovers that link for each refresh,
accepts only the official HTTPS host and parses the workbook's City/ULP/HSD
columns by header. V-Power columns are not substituted for regular fuel.

The live reader returned Bengaluru **ULP petrol ₹127.87/L** and **HSD diesel
₹131.54/L**. The workbook itself says **effective from 26 May 2026**; this date
is retained. Fetching it today does not verify today's outlet price. Pins say
`SHELL REF`; sheet/details show the grade, effective date, source and an explicit
instruction to confirm at the pump. These are published city references, not
station quotes. The source also says rates may vary within a city.

`tools/shell_price_probe.dart` repeats this public-source check without accounts,
device GPS or payment calls. The parser rejects missing/ambiguous assets, bad
headers, malformed/future/impossible dates, dates older than 366 days,
implausible rates and mismatched cities/states. Network or parsing failure
produces no Shell quote. Requests are deduplicated and cached for one hour;
failures retry after two minutes. The workbook is bounded to 2 MB compressed
and 8 MB declared expanded size, read in memory without filesystem extraction.

## Other official sources investigated

| Company/source | What the public source provides |
| --- | --- |
| [PPAC price build-up](https://ppac.gov.in/retail-selling-price-rsp-of-petrol-diesel-and-domestic-lpg/price-build-up-of-petrol-and-diesel) | Links to IOC/BPC/HPC price information; it is not a complete per-pump daily price feed. |
| [IndianOil](https://www.iocl.com/petrol-diesel-price) | Dealer-code SMS instructions and price build-up PDFs. IndianOil warns that outlet rates can vary. A specimen city code is not the code for every pump in that city. |
| [BPCL](https://www.bharatpetroleum.in/our-businesses/fuels-and-services/petro-prices) | Links to the [official outlet locator](https://hellobpcl.in/rolocator/) and Delhi build-up PDFs. A Delhi build-up is not a Bengaluru pump quote. |
| [HPCL](https://www.hindustanpetroleum.com/PriceBuildup) | Links to its location-based RSP map and price build-up documents. |
| [Nayara](https://www.nayaraenergy.com/petrol-pump-near-me) | Its official locator supports area/route/outlet-code lookup. Direct public-page requests from this environment returned HTTP 403; current outlet prices could not be verified. No challenge or access restriction was bypassed. |
| [Jio-bp](https://www.jiobp.com/locate-fuel-station) | Official locator and instructions to SMS `RSP` plus the four-digit outlet ID from a bill. No SMS was sent and no outlet ID was guessed. |

Each station sheet/details page now has a company-specific **Check official
prices** link, including when no price is available. No automated import of
per-outlet prices for IOC/BPCL/HPCL/Nayara/Jio-bp has been deployed by this change.

Shell's own explanation lists product/distribution/operating costs, central and
state taxes and margins. The reviewed pages do not establish a blanket extra
charge purely because a company is foreign owned. The app uses published rates,
not a speculative tax formula.

## Nayara discovery and taps

Mappls base-map labels and the Nearby result list are separate data surfaces.
A visible base-map pump could previously be ignored when its PIN was absent
from the paginated category result list. The first Nearby page now also requests
Nayara and legacy Essar names, deduplicates PINs and retains the category cursor.
Supplement failures do not turn valid category results into an error or sample
data. These two extra requests occur only on the first page of an area search.

Tapping an unlisted base-map POI requests Mappls Place Detail for that exact PIN.
Only a matching pump-like result is added; offices and mismatched PINs are
rejected. A pump imported this way survives an in-flight category response and
can be viewed in the list/details with its logo and Navigate action. Area
changes and inactive tabs discard stale tap responses. Duplicate sheets are
blocked, and an open sheet reacts when its published reference finishes loading.
Legacy Essar names receive the Nayara logo. Mappls records never become partners
or acquire a payment price through this lookup.

Native responses can depend on account API access and provider coverage. This
change does not promise that any provider returns every Indian outlet. The
new request/response paths are covered with injected SDK responses; the exact
pump in the user's screenshot still needs checking on their phone.

## Delivery

The configured Android build enables Mappls and is delivered as
`build/app/outputs/flutter-apk/fuel_stat.apk`, retaining the supplied Fuel Stat
logo, existing app ID/signing certificate and previous Navigate flow.

`flutter analyze` is clean. The full suite passes **147 tests**, including twelve
new brand-price/discovery regressions. The live Shell HTTP/workbook probe passed;
Nayara price access remains unverified because its public site returned 403.
The configured APK built successfully (214,681,665 bytes), packaged the brand
assets, and passed signature verification against the existing Mappls-registered
certificate. Delivery filenames were checked against the builder output by hash.
