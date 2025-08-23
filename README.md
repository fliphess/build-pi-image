# pi builder tool

This tool is heavily inspired and based on pi-gen, from which I used a lot of
functionality.

pi-gen is Copyright (c) 2015 Raspberry Pi (Trading) Ltd.

Rather than having stages, we build only a single stage: Our own image.

The image is build from modules, what used to be substages, containing a set of
configurations. To speed up the build, all packages are installed as much as
possible in a single run.

## Directories

We only build in a container, so paths don't have to be changed. We use a set of
static directories that reduce the amount of required variables massively.

We use the following directories:

- The `/work` directory, which contains our modules
- The `/build` directory, which contains the chroot and optional temporary files
- The `/deploy` directory, which is mounted to the host and will contain the
  image artifacts.

## The config

The config contains all the variables that can be changed and overrules.

To get started, use the `config.example` file and change what you know you need
and leave the other values out or set to the default values.

## Build an image

First install the required tools using `homebrew`:

```shell
brew install moreutils qemu docker
```

Then build the image and the container at once:

```shell
./pi-builder -c config --build-container --build
```

Or use:

```shell
./pi-builder -c config --all
```

## Run the image in qemu

if you build your image using the `--qemu` flag,
  you can boot the image locally using qemu:

```shell
./pi-buider.sh  \
  --qemu-run \
  --qemu-image deploy/image.img.gz
```
