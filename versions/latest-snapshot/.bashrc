#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '
. "$HOME/.cargo/env"

export ANDROID_NDK_HOME=/home/shen/Work/NDK/android-ndk-r30/
export NVIDIA_API_KEY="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"
