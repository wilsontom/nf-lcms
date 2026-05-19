FROM rocker/r-ver:4.3.3

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    gfortran \
    libbz2-dev \
    libcurl4-openssl-dev \
    libgit2-dev \
    libhdf5-dev \
    libjpeg-dev \
    liblzma-dev \
    libnetcdf-dev \
    libpng-dev \
    libssl-dev \
    libtiff5-dev \
    libxml2-dev \
    zlib1g-dev \
  && rm -rf /var/lib/apt/lists/*

COPY scripts/install_workflow_deps.R /tmp/install_workflow_deps.R

RUN Rscript /tmp/install_workflow_deps.R \
  && rm -f /tmp/install_workflow_deps.R

WORKDIR /workspace
