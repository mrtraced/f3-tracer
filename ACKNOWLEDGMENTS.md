# Acknowledgments

## f3 — Fight Flash Fraud

F3 SD Card Tester is a GUI wrapper built on top of **f3** by Michel Machado.

f3 is a simple tool that tests flash cards capacity and performance to see if
they live up to claimed specifications. It fills the device with pseudorandom
data and then checks if it returns the same on reading.

- **Project:** [github.com/AltraMayor/f3](https://github.com/AltraMayor/f3)
- **License:** GNU General Public License v3.0 (GPLv3)
- **Author:** Michel Machado (AltraMayor)

This application does **not** modify, link against, or redistribute f3 source
code or binaries. It invokes the user's locally installed `f3write` and
`f3read` executables as external processes. Users must install f3 separately
(e.g. `brew install f3`).

We are grateful to Michel Machado and all f3 contributors for creating and
maintaining this essential tool for verifying flash storage integrity.

## Other References

- f3 QT GUI by Tianze
- F3XSwift by Volker Runkel
