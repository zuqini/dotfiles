kfzy () {
  if [[ -n $1 ]]
  then
    if [[ -n $2 ]]
    then
      kubectl get $1 --sort-by=.metadata.creationTimestamp | grep $2 | tail -n 1 | awk '{print $1;}'
    else
      kubectl get pods --sort-by=.metadata.creationTimestamp | grep $1 | tail -n 1 | awk '{print $1;}'
    fi
  else
    kubectl get pods --sort-by=.metadata.creationTimestamp | tail -n 1 | awk '{print $1;}'
  fi
}

keb () {
  kubectl exec -it $(kfzy $1) -- bash
}

ff () {
    local space
    for space in $(rift-cli query displays | jq -r '.[] | .active_space_ids[], .inactive_space_ids[]'); do
        rift-cli query windows --space-id "$space"
    done | jq -r '.[] | [(.id | tojson), .app_name, .title] | @tsv' |
        fzf --delimiter '\t' --with-nth 2.. --bind 'enter:execute(rift-cli execute window focus --window-id {1})+abort'
}
