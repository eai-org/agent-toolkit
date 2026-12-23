---
name: quoted-fence-ends
description: A fixture skill whose blockquotes end without closing their fence, so the check must go on after each quote.
license: MIT
metadata:
  version: "1.0"
---

# Quoted fence ends

> ```sh
> a command in a fence that the quote never closes

The quote is over, so this [dangling link](missing.md) is reported.

> ```sh
> a command in a second fence that its quote never closes
```
a plain fence opens right after that quote, so this line stays code however far past the limit of 99 characters it runs
```

The plain fence is closed, so this [second dangling link](missing-too.md) is reported too.
