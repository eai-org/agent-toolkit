---
name: list-fence
description: A fixture skill whose list items open a fenced block on the marker line, which the check must skip.
license: MIT
metadata:
  version: "1.0"
---

# List fence

- ```sh
  a command inside the fenced block of a list item stays on one line, however far past the limit of 99 characters it runs
  ```

12. ~~~sh title="`run`"
    a tilde fence may have backticks after it, so this line stays code however far past the limit of 99 characters it runs
    ~~~

> 1) ```sh
>    a fence in a quoted list item is skipped too, so this line stays code however far past the limit of 99 characters it runs
>    ```

- > * ~~~sh
  >   a fence in a list inside a quoted list item, so this line stays code however far past the limit of 99 characters it runs
  >   ~~~

- ~~~sh
  a blank line does not end the block of a list item

      and deeper code stays code however far past the limit of 99 characters that this long line runs
	a tab-indented line stays code too, however far past the limit of 99 characters that this line runs
  ~~~

> - ~~~sh
>
>   the same in a quoted list item, so this line stays code however far past the limit of 99 characters
>   ~~~

- ~~~md
      ~~~
  a closing line indented 4 past the item's text is code, so this [template](template.md) is skipped
  ~~~
