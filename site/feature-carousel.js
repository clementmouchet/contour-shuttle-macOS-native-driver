const tabList = document.querySelector(".showcase-tabs");
const tabs = Array.from(tabList.querySelectorAll("[role='tab']"));
const slides = tabs.map((tab) => document.getElementById(tab.getAttribute("aria-controls")));

function selectTab(selectedIndex) {
  tabs.forEach((tab, index) => {
    const selected = index === selectedIndex;
    tab.setAttribute("aria-selected", String(selected));
    tab.tabIndex = selected ? 0 : -1;
    slides[index].hidden = !selected;
  });
}

tabs.forEach((tab, index) => tab.addEventListener("click", () => selectTab(index)));

tabList.addEventListener("keydown", (event) => {
  const currentIndex = tabs.indexOf(event.target);
  let nextIndex;
  switch (event.key) {
    case "ArrowRight": nextIndex = (currentIndex + 1) % tabs.length; break;
    case "ArrowLeft": nextIndex = (currentIndex + tabs.length - 1) % tabs.length; break;
    case "Home": nextIndex = 0; break;
    case "End": nextIndex = tabs.length - 1; break;
    default: return;
  }
  event.preventDefault();
  selectTab(nextIndex);
  tabs[nextIndex].focus();
});

tabList.hidden = false;
