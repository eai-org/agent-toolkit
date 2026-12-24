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

- ~~~sh
  a command in a fenced block that is never closed

The list item ended, so this [fourth dangling link](missing-unclosed.md) is reported.

> - ~~~sh
>   a command in a quoted fenced block that is never closed
>
> The list item ended, so this [fifth dangling link](missing-quoted-unclosed.md) is reported.

10. ~~~sh
    a command in a numbered list item that is never closed
11. The next item ends it, so this [sixth dangling link](missing-next-item.md) is reported.

- > ~~~sh
  > a command in a quote inside a list item that is never closed
> The list item ended, so this [seventh dangling link](missing-outer-item.md) is reported.

-	~~~sh
	a tab-indented command in a list item whose marker is followed by a tab
  The list item ended, so this [eighth dangling link](missing-tab.md) is reported.

- ~~~sh
  a command before a closing line that is indented 3 past the item's text
     ~~~

  The fence is closed, so this [ninth dangling link](missing-deep-closer.md) is reported.

>- > ~~~sh
>   > a [template](template.md) in a quote inside a list item, opened with no space before the marker
>  > The list item ended, so this [tenth dangling link](missing-no-space.md) is reported.
