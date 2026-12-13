export const withSprintMilestone = (filterParams, sprintMilestoneTitle) => {
  if (!sprintMilestoneTitle || filterParams.milestoneTitle || filterParams['not[milestoneTitle]']) {
    return filterParams;
  }

  return { ...filterParams, milestoneTitle: sprintMilestoneTitle };
};
