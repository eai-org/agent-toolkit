---
name: list-fence-ends
description: A fixture skill with prose after the fenced block of a list item, which the check must still read.
license: MIT
metadata:
  version: "1.0"
---

# List fence ends

> - ~~~sh
>   a command in a quoted list item
>   ~~~
>
> The fence is closed, so this [dangling link](missing-quoted.md) is reported.

- > ~~~sh
  > a command in a quote inside a list item
  > ~~~
  >
  > The fence is closed, so this [second dangling link](missing-item.md) is reported.

1. ```sh
   a command in a plain list item
   ```

The fence is closed, so this [third dangling link](missing-plain.md) is reported.
