import { withSprintMilestone } from '~/boards/sprint';

describe('withSprintMilestone', () => {
  it('selects the milestone of the sprint when no milestone is filtered', () => {
    expect(withSprintMilestone({ search: 'bug' }, '26.50')).toEqual({
      search: 'bug',
      milestoneTitle: '26.50',
    });
  });

  it.each([{ milestoneTitle: '27.10' }, { 'not[milestoneTitle]': '26.50' }])(
    'keeps the milestone filter %p',
    (filterParams) => {
      expect(withSprintMilestone(filterParams, '26.50')).toBe(filterParams);
    },
  );

  it('does nothing outside the sprint board', () => {
    const filterParams = {};

    expect(withSprintMilestone(filterParams, '')).toBe(filterParams);
  });
});
