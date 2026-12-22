proc descend[N: static int]() =
  when N > 0: descend[N - 1]()

descend[25]()
